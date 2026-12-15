use std::collections::HashMap;
use std::time::{SystemTime, UNIX_EPOCH};

use rand::Rng;

use super::sm3::sm3;

const SALT: &[u8] = b"dhzx";
const PAYLOAD_KEY: u8 = 0xD3;
const PAGE_ID: i64 = 6241;
const AID: i64 = 6383;
const FORTNIGHT_EPOCH: i64 = 1_721_836_800_000;

const ALPHABET_S3: &[u8] = b"ckdp1h4ZKsUB80/Mfvw36XIgR25+WQAlEi7NLboqYTOPuzmFjJnryx9HVGDaStCe";
const ALPHABET_S4: &[u8] = b"Dkdpgh2ZmsQB80/MfvV36XI1R45-WUAlEixNLwoqYTOPuzKFjJnry79HbGcaStCe";

pub const DEFAULT_BROWSER_INFO: &str = "1920|947|1920|1032|1920|1032|1920|1080|Win32";

const NOISE_MASKS: [u8; 3] = [0x91, 0x42, 0x2C];
const DATA_MASKS: [u8; 3] = [0x6E, 0xBD, 0xD3];

const FIELD_ORDER: [usize; 50] = [
    34, 44, 56, 61, 73, 29, 70, 45, 35, 49, 38, 66, 51, 68, 28, 48, 64, 47, 30, 71,
    26, 55, 31, 69, 59, 40, 62, 63, 27, 72, 41, 74, 57, 52, 42, 39, 33, 67, 53, 43,
    65, 46, 36, 24, 60, 32, 79, 80, 84, 85,
];

pub struct Signer {
    pub user_agent: String,
    pub browser_info: String,
}

impl Signer {
    pub fn new(user_agent: impl Into<String>) -> Self {
        Self {
            user_agent: user_agent.into(),
            browser_info: DEFAULT_BROWSER_INFO.to_string(),
        }
    }

    pub fn sign(&self, query: &str, body: &str) -> String {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_millis() as i64;
        self.sign_at(query, body, now)
    }

    pub fn sign_at(&self, query: &str, body: &str, now: i64) -> String {
        let mut rng = rand::thread_rng();
        let f = self.fields(query, body, now);

        let mut version = mask_pair(&mut rng, 1, 0, -1, -1);
        let p_noise = probe_noise(&mut rng) as i32;
        let hi = ((rng.gen_range(0..255) as u8) & 0x4D | 0xB2) as i32;
        version.extend_from_slice(&mask_pair(&mut rng, 1, 0, p_noise, hi));

        let mut checksum = 0u8;
        for &b in &version {
            checksum ^= b;
        }
        let mut plain = Vec::with_capacity(128);
        for &n in &FIELD_ORDER {
            let v = *f.get(&n).unwrap_or(&0);
            checksum ^= v;
            plain.push(v);
        }
        plain.extend_from_slice(&js_bytes(&self.browser_info));
        let tail_str = format!("{},", (now + 3) & 0xFF);
        plain.extend_from_slice(&js_bytes(&tail_str));
        plain.push(checksum);

        let chrome_band = rng.gen_range(0..40);
        let header = mask_pair(&mut rng, 3, 82, -1, chrome_band);
        let frame = expand_noise(&mut rng, &plain);

        let mut to_seal = Vec::with_capacity(version.len() + frame.len());
        to_seal.extend_from_slice(&version);
        to_seal.extend_from_slice(&frame);
        let sealed = rc4(&[PAYLOAD_KEY], &to_seal);

        let mut full = Vec::with_capacity(header.len() + sealed.len());
        full.extend_from_slice(&header);
        full.extend_from_slice(&sealed);
        b64(&full, ALPHABET_S4)
    }

    fn fields(&self, query: &str, body: &str, now: i64) -> HashMap<usize, u8> {
        let qd = digest_twice(query);
        let bd = digest_twice(body);
        let ua_rc4 = rc4(&[0, 1, 14], &js_bytes(self.user_agent.trim()));
        let ua_b64 = b64(&ua_rc4, ALPHABET_S3);
        let ud = sm3(ua_b64.as_bytes());

        let browser_bytes = js_bytes(&self.browser_info);
        let mut f = HashMap::with_capacity(56);
        f.insert(24, 41u8);
        f.insert(26, ((now - FORTNIGHT_EPOCH) / (1000 * 60 * 60 * 24 * 14)) as u8);
        f.insert(27, 6);
        f.insert(28, 3);
        f.insert(35, 1);
        f.insert(36, 0);
        f.insert(38, 0x21);
        f.insert(39, 0);
        f.insert(66, 3);
        f.insert(79, (browser_bytes.len() & 0xFF) as u8);
        f.insert(80, ((browser_bytes.len() >> 8) & 0xFF) as u8);

        let tail = js_bytes(&format!("{},", (now + 3) & 0xFF));
        f.insert(84, (tail.len() & 0xFF) as u8);
        f.insert(85, ((tail.len() >> 8) & 0xFF) as u8);

        let le = |f: &mut HashMap<usize, u8>, first: usize, v: i64, n: usize| {
            for i in 0..n {
                f.insert(first + i, ((v >> (8 * i)) & 0xFF) as u8);
            }
        };
        le(&mut f, 29, now, 6);
        le(&mut f, 44, 14, 4);
        le(&mut f, 40, 0, 4);
        le(&mut f, 60, now - 1, 6);
        le(&mut f, 67, PAGE_ID, 4);
        le(&mut f, 71, AID, 4);

        let chain = |f: &mut HashMap<usize, u8>, d: &[u8; 32], slots: [usize; 3], i0: usize, i1: usize, canary: [usize; 3]| {
            f.insert(slots[0], d[i0]);
            f.insert(slots[1], d[i1]);
            f.insert(slots[2], canary_of(d, canary[1] as u8, canary[0], canary[2] as u8));
        };
        chain(&mut f, &qd, [48, 49, 51], 9, 18, [3, 11, 12]);
        chain(&mut f, &bd, [52, 53, 55], 10, 19, [4, 8, 9]);
        chain(&mut f, &ud, [56, 57, 59], 11, 21, [5, 12, 13]);
        f
    }
}

fn digest_twice(text: &str) -> [u8; 32] {
    let mut input = Vec::with_capacity(text.len() + SALT.len());
    input.extend_from_slice(text.as_bytes());
    input.extend_from_slice(SALT);
    let d = sm3(&input);
    sm3(&d)
}

fn canary_of(d: &[u8], sentinel: u8, offset: usize, fallback: u8) -> u8 {
    for &b in &d[offset..] {
        if b != sentinel {
            return b;
        }
    }
    fallback
}

fn js_bytes(s: &str) -> Vec<u8> {
    let mut out = Vec::with_capacity(s.len());
    for u in s.encode_utf16() {
        if u & 0xFF00 != 0 {
            out.push((u >> 8) as u8);
        }
        out.push((u & 0xFF) as u8);
    }
    out
}

fn probe_noise(rng: &mut impl Rng) -> u8 {
    let mut v: u16 = rng.gen_range(0..240);
    if v > 109 {
        v += (v % 2) + 1;
    }
    v as u8
}

fn mask_pair(rng: &mut impl Rng, a: u8, b: u8, low: i32, high: i32) -> Vec<u8> {
    let noise: i32 = rng.gen_range(0..65535);
    let l = if low < 0 { (noise & 0xFF) as u8 } else { low as u8 };
    let h = if high < 0 { ((noise >> 8) & 0xFF) as u8 } else { high as u8 };
    vec![
        (l & 0xAA) | (a & 0x55),
        (l & 0x55) | (a & 0xAA),
        (h & 0xAA) | (b & 0x55),
        (h & 0x55) | (b & 0xAA),
    ]
}

fn expand_noise(rng: &mut impl Rng, body: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(body.len() * 4 / 3 + 4);
    for g in body.chunks(3) {
        if g.len() < 3 {
            out.push(g[0]);
            if g.len() > 1 && g[1] != 0 {
                out.push(g[1]);
            }
            continue;
        }
        let noise = rng.gen_range(0..1000) as u8;
        for i in 0..3 {
            out.push((noise & NOISE_MASKS[i]) | (g[i] & DATA_MASKS[i]));
        }
        out.push((g[0] & NOISE_MASKS[0]) | (g[1] & NOISE_MASKS[1]) | (g[2] & NOISE_MASKS[2]));
    }
    out
}

fn rc4(key: &[u8], data: &[u8]) -> Vec<u8> {
    let mut rbox = [0usize; 256];
    for i in 0..256 {
        rbox[255 - i] = i;
    }
    let mut j = 0usize;
    for i in 0..256 {
        j = (j * rbox[i] + j + key[i % key.len()] as usize) % 256;
        rbox.swap(i, j);
    }
    let mut out = vec![0u8; data.len()];
    let (mut i, mut j) = (0usize, 0usize);
    for (n, &c) in data.iter().enumerate() {
        i = (i + 1) % 256;
        j = (j + rbox[i]) % 256;
        rbox.swap(i, j);
        out[n] = c ^ (rbox[(rbox[i] + rbox[j]) % 256] as u8);
    }
    out
}

fn b64(data: &[u8], alphabet: &[u8]) -> String {
    let mut out = Vec::with_capacity((data.len() + 2) / 3 * 4);
    for chunk in data.chunks(3) {
        let mut blk = [0u8; 3];
        blk[..chunk.len()].copy_from_slice(chunk);
        let v = ((blk[0] as usize) << 16) | ((blk[1] as usize) << 8) | (blk[2] as usize);
        for (i, sh) in [18, 12, 6, 0].iter().enumerate() {
            if i <= chunk.len() {
                out.push(alphabet[(v >> sh) & 0x3F]);
            }
        }
    }
    while out.len() % 4 != 0 {
        out.push(b'=');
    }
    String::from_utf8(out).unwrap_or_default()
}

#[cfg(test)]
mod tests {
    use super::Signer;

    #[test]
    fn test_abogus_produces_valid_signature() {
        let s = Signer::new("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36");
        let sig = s.sign_at("device_platform=webapp&aid=6383", "", 1_760_000_000_000);
        assert!(sig.len() > 80);
        assert!(sig.ends_with('=') || sig.len() % 4 == 0);
    }
}
