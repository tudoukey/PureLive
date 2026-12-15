use serde::Serialize;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BiliDanmaku {
    pub id: String,
    pub at_ms: i64,
    pub mode: i32,
    pub color: u32,
    pub text: String,
}

struct ProtoReader<'a> {
    buf: &'a [u8],
    pos: usize,
}

impl<'a> ProtoReader<'a> {
    fn eof(&self) -> bool {
        self.pos >= self.buf.len()
    }

    fn read_varint(&mut self) -> Option<u64> {
        let mut val = 0u64;
        let mut shift = 0u32;
        while self.pos < self.buf.len() && shift < 64 {
            let b = self.buf[self.pos];
            self.pos += 1;
            val |= ((b & 0x7F) as u64) << shift;
            if (b & 0x80) == 0 {
                return Some(val);
            }
            shift += 7;
        }
        None
    }

    fn read_tag(&mut self) -> Option<(u64, u64)> {
        if self.eof() {
            return None;
        }
        let tag = self.read_varint()?;
        Some((tag >> 3, tag & 0x7))
    }

    fn read_bytes(&mut self) -> Option<&'a [u8]> {
        let len = self.read_varint()? as usize;
        if len > self.buf.len() - self.pos {
            return None;
        }
        let s = &self.buf[self.pos..self.pos + len];
        self.pos += len;
        Some(s)
    }

    fn skip(&mut self, wire: u64) -> Option<()> {
        match wire {
            0 => {
                self.read_varint()?;
                Some(())
            }
            1 => {
                if self.buf.len() - self.pos < 8 {
                    return None;
                }
                self.pos += 8;
                Some(())
            }
            2 => {
                self.read_bytes()?;
                Some(())
            }
            5 => {
                if self.buf.len() - self.pos < 4 {
                    return None;
                }
                self.pos += 4;
                Some(())
            }
            _ => None,
        }
    }
}

pub fn parse_danmaku_seg(data: &[u8], limit: usize) -> Vec<BiliDanmaku> {
    let mut out = Vec::new();
    if data.is_empty() {
        return out;
    }
    let mut r = ProtoReader { buf: data, pos: 0 };
    while let Some((field, wire)) = r.read_tag() {
        if field == 1 && wire == 2 {
            if limit > 0 && out.len() >= limit {
                break;
            }
            let Some(raw) = r.read_bytes() else { break };
            if let Some(dm) = parse_elem(raw) {
                out.push(dm);
            }
        } else if r.skip(wire).is_none() {
            break;
        }
    }
    out
}

fn parse_elem(raw: &[u8]) -> Option<BiliDanmaku> {
    let mut id: i64 = 0;
    let mut at_ms: i64 = 0;
    let mut mode: i32 = 1;
    let mut color: u32 = 0xFFFFFF;
    let mut text = String::new();

    let mut r = ProtoReader { buf: raw, pos: 0 };
    while let Some((field, wire)) = r.read_tag() {
        match field {
            1 if wire == 0 => id = r.read_varint()? as i64,
            2 if wire == 0 => at_ms = (r.read_varint()? as i32).max(0) as i64,
            3 if wire == 0 => mode = r.read_varint()? as i32,
            5 if wire == 0 => color = r.read_varint()? as u32,
            7 if wire == 2 => {
                let b = r.read_bytes()?;
                text = String::from_utf8_lossy(b).into_owned();
            }
            _ => r.skip(wire)?,
        }
    }
    if text.trim().is_empty() {
        return None;
    }
    Some(BiliDanmaku {
        id: id.to_string(),
        at_ms,
        mode,
        color,
        text,
    })
}

#[cfg(test)]
mod tests {
    use super::parse_danmaku_seg;

    #[test]
    fn test_parse_danmaku_proto() {
        // Elem: id=42 (0x08, 0x2a), progress=1500 (0x10, 0xdc, 0x0b), mode=1 (0x18, 0x01), content="hi" (0x3a, 0x02, 'h', 'i')
        let elem = vec![0x08, 0x2a, 0x10, 0xdc, 0x0b, 0x18, 0x01, 0x3a, 0x02, b'h', b'i'];
        let mut msg = vec![0x0a, elem.len() as u8];
        msg.extend_from_slice(&elem);
        let parsed = parse_danmaku_seg(&msg, 100);
        assert_eq!(parsed.len(), 1);
        assert_eq!(parsed[0].id, "42");
        assert_eq!(parsed[0].at_ms, 1500);
        assert_eq!(parsed[0].text, "hi");
    }
}
