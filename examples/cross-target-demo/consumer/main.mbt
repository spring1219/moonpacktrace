fn main {
  if @gauge.reading() != 42 {
    abort("expected reading 42")
  }
  println("gauge reading: 42")
}
