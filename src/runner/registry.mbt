///|
pub struct LoopbackRegistry {
  target_url_path : String
  mut active_zip_bytes : Bytes
  mut active_zip_sha256 : String
  mut target_zip_fetches : Int32
  mut last_served_sha256 : String
  upstream_base : String
  upstream_cache_dir : String?
  memory_upstream_cache : Map[String, Bytes]
  mut upstream_fetches : Int32
  mut upstream_error : String
}

///|
pub fn LoopbackRegistry::new(
  owner : String,
  pkg : String,
  version : String,
  initial_bytes : Bytes,
  initial_sha256 : String,
  upstream_base : String,
  upstream_cache_dir : String?,
) -> LoopbackRegistry {
  {
    target_url_path: "/user/" + owner + "/" + pkg + "/" + version + ".zip",
    active_zip_bytes: initial_bytes,
    active_zip_sha256: initial_sha256,
    target_zip_fetches: 0,
    last_served_sha256: "",
    upstream_base,
    upstream_cache_dir,
    memory_upstream_cache: Map([]),
    upstream_fetches: 0,
    upstream_error: "",
  }
}

///|
pub fn LoopbackRegistry::set_trial_zip(
  self : LoopbackRegistry,
  zip_bytes : Bytes,
  zip_sha256 : String,
) -> Unit {
  self.active_zip_bytes = zip_bytes
  self.active_zip_sha256 = zip_sha256
  self.target_zip_fetches = 0
  self.last_served_sha256 = ""
  self.upstream_error = ""
}

///|
fn strip_query(path : String) -> String {
  let chars = path.to_array()
  let sb = StringBuilder()
  for c in chars {
    if c == '?' {
      break
    }
    sb.write_char(c)
  }
  sb.to_string()
}

///|
fn strip_user_prefix(path : String) -> String? {
  if !path.has_prefix("/user/") || !path.has_suffix(".zip") {
    return None
  }
  // Moon encodes the package (including any inner slashes) and the
  // version separately. Decode only these two escapes, once, before validation.
  let raw = path[6:].to_owned()
  guard raw.find("/") is Some(first) &&
    raw.rev_find("/") is Some(last) &&
    first < last else {
    return None
  }
  let pkg = raw[first + 1:last]
    .to_owned()
    .replace_all(old="%2F", new="/")
    .replace_all(old="%2f", new="/")
  let file = raw[last + 1:]
    .to_owned()
    .replace_all(old="%2B", new="+")
    .replace_all(old="%2b", new="+")
  let rel = raw[:first].to_owned() + "/" + pkg + "/" + file
  match @core.validate_registry_zip_rel_path(rel) {
    Ok((owner, pkg, ver)) => Some(owner + "/" + pkg + "/" + ver + ".zip")
    Err(_) => None
  }
}

///|
async fn send_zip_response(
  conn : @http.ServerConnection,
  payload : Bytes,
) -> Unit {
  let headers : Map[@http.CaseInsensitiveString, String] = Map([
    (@http.CaseInsensitiveString("Content-Type"), "application/zip"),
    (
      @http.CaseInsensitiveString("Content-Length"),
      payload.length().to_string(),
    ),
    (@http.CaseInsensitiveString("Connection"), "close"),
  ])
  conn.send_response(200, "OK", extra_headers=headers)
  conn.write(payload)
  conn.end_response()
}

///|
async fn send_not_found(conn : @http.ServerConnection) -> Unit {
  let body = "not found"
  let headers : Map[@http.CaseInsensitiveString, String] = Map([
    (@http.CaseInsensitiveString("Content-Type"), "text/plain"),
    (@http.CaseInsensitiveString("Content-Length"), body.length().to_string()),
    (@http.CaseInsensitiveString("Connection"), "close"),
  ])
  conn.send_response(404, "Not Found", extra_headers=headers)
  conn.write_string(body)
  conn.end_response()
}

///|
async fn fetch_upstream_zip(
  state : LoopbackRegistry,
  clean_path : String,
  rel_zip : String,
) -> Bytes? {
  match state.memory_upstream_cache.get(rel_zip) {
    Some(b) => return Some(b)
    None => ()
  }
  match state.upstream_cache_dir {
    Some(cache_root) => {
      let c1 = join_path(join_path(cache_root, "cache"), rel_zip)
      if (@fs.exists(c1) catch { _ => false }) {
        let loaded = Some(@fs.read_file(c1).binary()) catch { _ => None }
        match loaded {
          Some(b) => {
            state.memory_upstream_cache[rel_zip] = b
            return Some(b)
          }
          None => ()
        }
      }
      let c2 = join_path(cache_root, rel_zip)
      if (@fs.exists(c2) catch { _ => false }) {
        let loaded = Some(@fs.read_file(c2).binary()) catch { _ => None }
        match loaded {
          Some(b) => {
            state.memory_upstream_cache[rel_zip] = b
            return Some(b)
          }
          None => ()
        }
      }
    }
    None => ()
  }
  if state.upstream_base.is_empty() || state.upstream_base == "offline" {
    return None
  }
  let base = if state.upstream_base.has_suffix("/") {
    let arr = state.upstream_base.to_array()
    let sb = StringBuilder()
    for i = 0; i < arr.length() - 1; i = i + 1 {
      sb.write_char(arr[i])
    }
    sb.to_string()
  } else {
    state.upstream_base
  }
  let url = base + clean_path
  let res = Some(@http.get(url)) catch { _ => None }
  match res {
    Some((resp, data)) =>
      if resp.code == 200 {
        let bytes = data.binary()
        state.memory_upstream_cache[rel_zip] = bytes
        state.upstream_fetches = state.upstream_fetches + 1
        Some(bytes)
      } else {
        None
      }
    None => None
  }
}

///|
pub async fn handle_registry_request(
  state : LoopbackRegistry,
  req : @http.Request,
  conn : @http.ServerConnection,
) -> Unit {
  let clean_path = strip_query(req.path)
  if req.meth != @http.RequestMethod::Get {
    send_not_found(conn)
    return
  }
  guard strip_user_prefix(clean_path) is Some(rel_zip) else {
    send_not_found(conn)
    return
  }
  if "/user/" + rel_zip == state.target_url_path {
    state.target_zip_fetches = state.target_zip_fetches + 1
    state.last_served_sha256 = state.active_zip_sha256
    send_zip_response(conn, state.active_zip_bytes)
    return
  }
  match fetch_upstream_zip(state, clean_path, rel_zip) {
    Some(bytes) => send_zip_response(conn, bytes)
    None => {
      if state.upstream_error.is_empty() {
        let reason = if state.upstream_base.is_empty() ||
          state.upstream_base == "offline" {
          "offline registry cache miss for "
        } else {
          "failed to fetch upstream dependency "
        }
        state.upstream_error = reason + rel_zip
      }
      send_not_found(conn)
    }
  }
}
