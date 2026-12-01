//! The binding pattern: one struct that owns the engine's session, exposed to JavaScript through
//! wasm-bindgen. Every name from `my_engine*` is a placeholder; each comment says which upstream API
//! to map. Keep the surface small: commands go through `run`, the host draws its own UI from `state`.

use serde_json::Value;
use wasm_bindgen::prelude::*;

#[wasm_bindgen]
pub struct Engine {
    /// The engine's editing session: document, selection, undo history.
    s: my_engine::Session,
    /// The last raster (RGBA, straight alpha). Kept here so the host reads it in place through a view
    /// over wasm memory (`pixels_ptr`) instead of receiving a copy of several MB per paint.
    px: Vec<u8>,
}

#[wasm_bindgen]
extern "C" {
    #[wasm_bindgen(js_namespace = console, js_name = error)]
    fn console_error(s: &str);
}

/// Without a hook a Rust panic reaches the browser as a bare "unreachable" trap. With it, the panic
/// message is in the console first. Installed once, from every constructor.
fn panic_to_console() {
    static ONCE: std::sync::Once = std::sync::Once::new();
    ONCE.call_once(|| {
        let prev = std::panic::take_hook();
        std::panic::set_hook(Box::new(move |info| {
            console_error(&format!("engine panic: {info}"));
            prev(info);
        }));
    });
}

fn err(e: impl std::fmt::Display) -> JsError {
    JsError::new(&e.to_string())
}

#[wasm_bindgen]
impl Engine {
    /// A new, empty document. Map to the session constructor that starts with one.
    #[wasm_bindgen(constructor)]
    pub fn new() -> Engine {
        panic_to_console();
        Engine { s: my_engine::Session::with_new(), px: Vec::new() }
    }

    /// A document from its file bytes; `name`'s extension picks the format.
    /// Map to the engine's "open from bytes" (never a path: there is no filesystem).
    pub fn open(name: &str, bytes: &[u8]) -> Result<Engine, JsError> {
        panic_to_console();
        let s = my_engine::Session::open_bytes(name, bytes).map_err(err)?;
        Ok(Engine { s, px: Vec::new() })
    }

    /// Register a font (TTF/OTF/TTC). The browser has no system fonts: the host must add every face
    /// the documents use, or layout falls back and measures differently. Returns faces added.
    pub fn add_font(bytes: Vec<u8>) -> usize {
        panic_to_console();
        my_engine_fonts::FontDb::global().add_font(bytes)
    }

    /// Run command `id` with JSON params and return its JSON result: the same command registry the
    /// engine's own UI, CLI or automation use. An unknown id or bad params is an `Error` in JS.
    pub fn run(&mut self, id: &str, params: &str) -> Result<String, JsError> {
        let v: Value = if params.is_empty() { Value::Null } else { serde_json::from_str(params).map_err(err)? };
        Ok(self.s.execute(id, &v).map_err(err)?.to_string())
    }

    /// What the host needs to draw its own chrome (selection, caret, undo state...) as JSON.
    pub fn state(&self) -> String {
        self.s.state_json().to_string()
    }

    /// Pixel size of page/slide `index` at `scale` (pixels per point): [w, h].
    pub fn pixel_size(&self, index: usize, scale: f64) -> Vec<u32> {
        let (w, h) = self.s.page_size(index);
        let k = clamp_scale(scale);
        vec![(w * k).ceil() as u32, (h * k).ceil() as u32]
    }

    /// Rasterise page/slide `index` into the engine's own buffer and return its length in bytes
    /// (w*h*4). Read it through a view at `pixels_ptr()` made right after this call.
    pub fn render_in_place(&mut self, index: usize, scale: f64) -> usize {
        let opts = my_engine_render::RenderOpts { scale: clamp_scale(scale), ..Default::default() };
        self.px = my_engine_render::render(self.s.document(), index, &opts).to_straight();
        self.px.len()
    }

    /// Where the last raster starts in wasm memory. Valid until the next render or memory growth.
    pub fn pixels_ptr(&self) -> *const u8 {
        self.px.as_ptr()
    }

    /// The document as file bytes in `format` (e.g. the native format, or "pdf").
    pub fn save(&mut self, format: &str) -> Result<Vec<u8>, JsError> {
        my_engine::save_bytes(self.s.document(), format).map_err(err)
    }
}

/// A bad scale from the host (0, NaN, huge) must not ask the rasteriser for a giant or empty buffer.
fn clamp_scale(scale: f64) -> f64 {
    if scale.is_finite() { scale.clamp(0.02, 8.0) } else { 1.0 }
}
