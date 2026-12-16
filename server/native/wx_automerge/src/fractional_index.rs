//! Fractional indexing: string keys that sort between their neighbours, compared
//! bytewise. The same algorithm as `Wx.FractionalIndex` and WxCore's
//! `FractionalIndex` (fixtures/fractional_index.json); pages use it for block
//! positions.

const DIGITS: &[u8] = b"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";
const SMALLEST_INTEGER: &str = "A00000000000000000000000000";

fn digit(c: u8) -> Result<usize, String> {
    DIGITS.iter().position(|&d| d == c).ok_or_else(|| format!("invalid digit {}", c as char))
}

fn integer_length(head: u8) -> Result<usize, String> {
    match head {
        b'a'..=b'z' => Ok((head - b'a') as usize + 2),
        b'A'..=b'Z' => Ok((b'Z' - head) as usize + 2),
        _ => Err(format!("invalid head {}", head as char)),
    }
}

fn integer_part(key: &str) -> Result<&str, String> {
    let head = *key.as_bytes().first().ok_or("empty key")?;
    let n = integer_length(head)?;
    if n > key.len() {
        return Err(format!("invalid key {key}"));
    }
    Ok(&key[..n])
}

/// Whether `key` is a well-formed key.
pub fn valid(key: &str) -> bool {
    validate(key).is_ok()
}

fn validate(key: &str) -> Result<(), String> {
    if key == SMALLEST_INTEGER {
        return Err(format!("invalid key {key}"));
    }
    let i = integer_part(key)?;
    for &c in key.as_bytes() {
        digit(c)?;
    }
    if key.len() > i.len() && key.ends_with('0') {
        return Err(format!("trailing zero in {key}"));
    }
    Ok(())
}

fn midpoint(a: &str, b: Option<&str>) -> Result<String, String> {
    if let Some(b) = b {
        if a >= b {
            return Err(format!("{a} is not before {b}"));
        }
    }
    if a.ends_with('0') || b.map_or(false, |b| b.ends_with('0')) {
        return Err("trailing zero".into());
    }
    if let Some(b) = b {
        let (ab, bb) = (a.as_bytes(), b.as_bytes());
        let mut n = 0;
        while n < bb.len() && (if n < ab.len() { ab[n] } else { b'0' }) == bb[n] {
            n += 1;
        }
        if n > 0 {
            let rest_a = if n < a.len() { &a[n..] } else { "" };
            return Ok(format!("{}{}", &b[..n], midpoint(rest_a, Some(&b[n..]))?));
        }
    }
    let da = match a.as_bytes().first() {
        Some(&c) => digit(c)?,
        None => 0,
    };
    let db = match b.and_then(|b| b.as_bytes().first().copied()) {
        Some(c) => digit(c)?,
        None => DIGITS.len(),
    };
    if db - da > 1 {
        return Ok((DIGITS[(da + db + 1) / 2] as char).to_string());
    }
    if let Some(b) = b {
        if b.len() > 1 {
            return Ok(b[..1].to_string());
        }
    }
    let rest_a = if a.is_empty() { "" } else { &a[1..] };
    Ok(format!("{}{}", DIGITS[da] as char, midpoint(rest_a, None)?))
}

fn increment(x: &str) -> Option<String> {
    let bytes = x.as_bytes();
    let head = bytes[0];
    let mut rest: Vec<u8> = bytes[1..].to_vec();
    let mut i = rest.len() as isize - 1;
    while i >= 0 {
        let d = DIGITS.iter().position(|&c| c == rest[i as usize]).unwrap_or(0) + 1;
        if d == DIGITS.len() {
            rest[i as usize] = b'0';
            i -= 1;
        } else {
            rest[i as usize] = DIGITS[d];
            return Some(format!("{}{}", head as char, String::from_utf8(rest).ok()?));
        }
    }
    if head == b'Z' {
        return Some("a0".into());
    }
    if head == b'z' {
        return None;
    }
    let next = head + 1;
    if next > b'a' {
        rest.push(b'0');
    } else {
        rest.pop();
    }
    Some(format!("{}{}", next as char, String::from_utf8(rest).ok()?))
}

fn decrement(x: &str) -> Option<String> {
    let bytes = x.as_bytes();
    let head = bytes[0];
    let mut rest: Vec<u8> = bytes[1..].to_vec();
    let mut i = rest.len() as isize - 1;
    while i >= 0 {
        let d = DIGITS.iter().position(|&c| c == rest[i as usize]).unwrap_or(0) as isize - 1;
        if d == -1 {
            rest[i as usize] = DIGITS[DIGITS.len() - 1];
            i -= 1;
        } else {
            rest[i as usize] = DIGITS[d as usize];
            return Some(format!("{}{}", head as char, String::from_utf8(rest).ok()?));
        }
    }
    if head == b'a' {
        return Some(format!("Z{}", DIGITS[DIGITS.len() - 1] as char));
    }
    if head == b'A' {
        return None;
    }
    let previous = head - 1;
    if previous < b'Z' {
        rest.push(DIGITS[DIGITS.len() - 1]);
    } else {
        rest.pop();
    }
    Some(format!("{}{}", previous as char, String::from_utf8(rest).ok()?))
}

/// A key after `a` and before `b`; either may be none.
pub fn key_between(a: Option<&str>, b: Option<&str>) -> Result<String, String> {
    if let Some(a) = a {
        validate(a)?;
    }
    if let Some(b) = b {
        validate(b)?;
    }
    if let (Some(a), Some(b)) = (a, b) {
        if a >= b {
            return Err(format!("{a} is not before {b}"));
        }
    }
    match (a, b) {
        (None, None) => Ok("a0".into()),
        (None, Some(b)) => {
            let ib = integer_part(b)?;
            let fb = &b[ib.len()..];
            if ib == SMALLEST_INTEGER {
                return Ok(format!("{ib}{}", midpoint("", Some(fb))?));
            }
            if ib < b {
                return Ok(ib.to_string());
            }
            decrement(ib).ok_or_else(|| format!("cannot go before {b}"))
        }
        (Some(a), None) => {
            let ia = integer_part(a)?;
            let fa = &a[ia.len()..];
            if let Some(i) = increment(ia) {
                return Ok(i);
            }
            Ok(format!("{ia}{}", midpoint(fa, None)?))
        }
        (Some(a), Some(b)) => {
            let ia = integer_part(a)?;
            let fa = &a[ia.len()..];
            let ib = integer_part(b)?;
            let fb = &b[ib.len()..];
            if ia == ib {
                return Ok(format!("{ia}{}", midpoint(fa, Some(fb))?));
            }
            let i = increment(ia).ok_or_else(|| format!("cannot go after {a}"))?;
            if i.as_str() < b {
                return Ok(i);
            }
            Ok(format!("{ia}{}", midpoint(fa, None)?))
        }
    }
}

#[cfg(test)]
mod tests {
    /// The shared cases (fixtures/fractional_index.json), as WxCore and Wx.FractionalIndex pass them.
    #[test]
    fn fixture() {
        let path = concat!(env!("CARGO_MANIFEST_DIR"), "/../../../fixtures/fractional_index.json");
        let fixture: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(path).unwrap()).unwrap();
        for c in fixture["cases"].as_array().unwrap() {
            let (a, b) = (c["a"].as_str(), c["b"].as_str());
            let got = super::key_between(a, b);
            match c["expected"].as_str() {
                Some(expected) => assert_eq!(got.as_deref(), Ok(expected), "{a:?} {b:?}"),
                None => assert!(got.is_err(), "{a:?} {b:?} should fail: {got:?}"),
            }
        }
    }
}
