use oxipng::{Options, StripChunks};

use crate::Settings;

pub fn optimize(input: &[u8], settings: &Settings) -> Result<Option<Vec<u8>>, String> {
    let mut options = Options::from_preset(settings.png_level.min(6));
    options.strip = if settings.png_strip {
        StripChunks::Safe
    } else {
        StripChunks::None
    };
    options.fix_errors = false;

    match oxipng::optimize_from_memory(input, &options) {
        Ok(bytes) => Ok(Some(bytes)),
        Err(err) => Err(err.to_string()),
    }
}
