const BOM: &[u8] = &[0xEF, 0xBB, 0xBF];

fn strip_bom(input: &[u8]) -> &[u8] {
    input.strip_prefix(BOM).unwrap_or(input)
}

pub fn json(input: &[u8]) -> Result<Option<Vec<u8>>, String> {
    let value: serde_json::Value =
        serde_json::from_slice(strip_bom(input)).map_err(|err| format!("invalid json: {}", err))?;
    serde_json::to_vec(&value)
        .map(Some)
        .map_err(|err| err.to_string())
}

fn contains(haystack: &[u8], needle: &[u8]) -> bool {
    haystack.windows(needle.len()).any(|window| window == needle)
}

pub fn xml(input: &[u8]) -> Result<Option<Vec<u8>>, String> {
    let source = strip_bom(input);

    if contains(source, b"<![CDATA[") || contains(source, b"xml:space") {
        return Ok(None);
    }

    let mut output: Vec<u8> = Vec::with_capacity(source.len());
    let mut index = 0;
    let mut in_tag = false;
    let mut quote: u8 = 0;

    while index < source.len() {
        let byte = source[index];

        if in_tag {
            output.push(byte);
            if quote != 0 {
                if byte == quote {
                    quote = 0;
                }
            } else if byte == b'"' || byte == b'\'' {
                quote = byte;
            } else if byte == b'>' {
                in_tag = false;
            }
            index += 1;
            continue;
        }

        if source[index..].starts_with(b"<!--") {
            match find(&source[index + 4..], b"-->") {
                Some(end) => {
                    index += 4 + end + 3;
                    continue;
                }
                None => return Err("unterminated xml comment".to_string()),
            }
        }

        if byte == b'<' {
            in_tag = true;
            output.push(byte);
            index += 1;
            continue;
        }

        if byte.is_ascii_whitespace() {
            let start = index;
            while index < source.len() && source[index].is_ascii_whitespace() {
                index += 1;
            }
            let previous = output.last().copied();
            let next = source.get(index).copied();
            let after_tag = previous.is_none() || previous == Some(b'>');
            let before_tag = next.is_none() || next == Some(b'<');
            if !(after_tag && before_tag) {
                output.extend_from_slice(&source[start..index]);
            }
            continue;
        }

        output.push(byte);
        index += 1;
    }

    if in_tag {
        return Err("unterminated xml tag".to_string());
    }

    Ok(Some(output))
}

fn find(haystack: &[u8], needle: &[u8]) -> Option<usize> {
    haystack
        .windows(needle.len())
        .position(|window| window == needle)
}
