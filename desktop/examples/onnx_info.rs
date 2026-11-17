//! Print an ONNX model's inputs, outputs and metadata: `cargo run --release --example onnx_info -- model.onnx`
fn main() {
    let path = std::env::args().nth(1).expect("model path");
    let env = ort::init().build().unwrap();
    let s = ort::session::Session::builder(&env).unwrap().commit_from_file(&path).unwrap();
    for i in s.inputs() {
        println!("in  {} {:?}", i.name(), i.dtype());
    }
    for o in s.outputs() {
        println!("out {} {:?}", o.name(), o.dtype());
    }
    let m = s.metadata().unwrap();
    for k in m.custom_keys().unwrap() {
        println!("meta {k} = {}", m.custom(&k).unwrap_or_default());
    }
}
