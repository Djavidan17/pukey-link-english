//! Shared by the Windows transport and the service. No dictionary is accepted over the network.
use flate2::{read::ZlibDecoder, write::ZlibEncoder, Compression};
use hmac::{Hmac, Mac};
use serde::de::{self, DeserializeSeed, Deserializer, Visitor};
use serde_json::{json, Map, Value as V};
use sha2::Sha256;
use std::{
    fmt,
    io::{Read, Write},
    slice,
};
pub const MAX: usize = 16384;
const KEYS:&str="version players cups local round phase active selfId shuffleId trickQueue dice settings hostId kind order direction winner summary log activeSouls rules ruleTarget roundLimitCard roundBanCard coins rerollCost offer last resultVersion performanceVersion resultRevealed lastRolls diceSides awaitingDiscard waitingSeats turnMs mode speed cap stage bout strong femmeCap id name seat role intox lives cards selected departed forbidden soulKey status portrait played meterStatuses key short detail effect drink multiplier description stages cost reward abv slot selectedBy broken boosted visible limitedCard bannedCard canSwap soulOptions need overflow discardNeed rewards bottles uid symbol target level gate required details disabled turns sequence votes skipped player roundKind candidates results history leader entries animationCups delta before value overkill point revision leaders drinks tricks degrees water count 1 2 3 4 coinBalances guest femme discardReward victoryIncome menuReward menuBreakdown base special sameCount duelRules duelRewards duelMenus";
fn keys() -> &'static [&'static str] {
    static K: std::sync::OnceLock<Vec<&'static str>> = std::sync::OnceLock::new();
    K.get_or_init(|| KEYS.split_ascii_whitespace().collect())
}
fn key(s: &str, encode: bool) -> Option<String> {
    if encode {
        Some(keys().iter().position(|x| *x == s)?.to_string())
    } else {
        let n = s.parse::<usize>().ok()?;
        if n.to_string() != s {
            return None;
        }
        Some(keys().get(n)?.to_string())
    }
}
fn convert(v: &V, encode: bool) -> Option<V> {
    Some(match v {
        V::Object(o) => V::Object(
            o.iter()
                .map(|(k, v)| Some((key(k, encode)?, convert(v, encode)?)))
                .collect::<Option<_>>()?,
        ),
        V::Array(a) => V::Array(
            a.iter()
                .map(|v| convert(v, encode))
                .collect::<Option<_>>()?,
        ),
        _ => v.clone(),
    })
}
// Reject duplicates, excessive nesting and non-integer numbers while parsing, including escaped aliases.
#[derive(Clone, Copy)]
struct Strict(u8);
impl<'de> DeserializeSeed<'de> for Strict {
    type Value = V;
    fn deserialize<D: Deserializer<'de>>(self, d: D) -> Result<V, D::Error> {
        if self.0 > 16 {
            return Err(de::Error::custom("depth"));
        }
        d.deserialize_any(self)
    }
}
impl<'de> Visitor<'de> for Strict {
    type Value = V;
    fn expecting(&self, f: &mut fmt::Formatter) -> fmt::Result {
        write!(f, "bounded JSON")
    }
    fn visit_unit<E>(self) -> Result<V, E> {
        Ok(V::Null)
    }
    fn visit_bool<E>(self, x: bool) -> Result<V, E> {
        Ok(x.into())
    }
    fn visit_str<E>(self, x: &str) -> Result<V, E> {
        Ok(x.into())
    }
    fn visit_u64<E: de::Error>(self, x: u64) -> Result<V, E> {
        self.visit_i64(i64::try_from(x).map_err(|_| E::custom("range"))?)
    }
    fn visit_i64<E: de::Error>(self, x: i64) -> Result<V, E> {
        i32::try_from(x)
            .map(V::from)
            .map_err(|_| E::custom("range"))
    }
    fn visit_seq<A: de::SeqAccess<'de>>(self, mut a: A) -> Result<V, A::Error> {
        let mut out = Vec::new();
        while let Some(v) = a.next_element_seed(Strict(self.0 + 1))? {
            out.push(v)
        }
        Ok(V::Array(out))
    }
    fn visit_map<A: de::MapAccess<'de>>(self, mut m: A) -> Result<V, A::Error> {
        let mut out = Map::new();
        while let Some(k) = m.next_key::<String>()? {
            if out.contains_key(&k) || k.contains('\0') {
                return Err(de::Error::custom("key"));
            }
            out.insert(k, m.next_value_seed(Strict(self.0 + 1))?);
        }
        Ok(V::Object(out))
    }
}
pub fn parse(b: &[u8]) -> Option<V> {
    if b.len() > MAX {
        return None;
    }
    let mut d = serde_json::Deserializer::from_slice(b);
    let out = Strict(0).deserialize(&mut d).ok()?;
    d.end().ok()?;
    Some(out)
}
pub fn mac(key: &[u8], data: &[u8]) -> Hmac<Sha256> {
    let mut m = Hmac::<Sha256>::new_from_slice(key).unwrap();
    m.update(data);
    m
}
pub fn sign(key: &[u8], data: &[u8]) -> String {
    hex::encode(mac(key, data).finalize().into_bytes())
}
pub fn validated(v: &V) -> Option<u64> {
    let rev = v["version"].as_u64()?;
    let duel = v["settings"]["mode"] == "duel" && v["players"].as_array()?.len() == 2;
    if rev == 0
        || !match v["phase"].as_str()? {
            "dice" | "souls" | "direction" | "act" | "result" | "ended" => true,
            "choose-rule" | "review-rule" | "choose-menu" | "review-menu" => duel,
            _ => false,
        }
        || !(1..=4).contains(&v["selfId"].as_u64()?)
        || !(2..=4).contains(&v["players"].as_array()?.len())
        || !v["local"]["cards"].is_array()
        || !v["cups"].is_array()
        || !v["trickQueue"].is_array()
    {
        return None;
    }
    let mut seen = 0;
    for p in v["players"].as_array()? {
        let id = p["id"].as_u64()?;
        if !(1..=4).contains(&id)
            || seen & (1 << id) != 0
            || !p["cards"].is_u64()
            || !p["name"].is_string()
            || p.get("hand").is_some()
            || p.get("soulOptions").is_some()
        {
            return None;
        }
        seen |= 1 << id;
    }
    if seen & (1 << v["selfId"].as_u64()?) == 0 {
        return None;
    }
    Some(rev)
}
fn frame(op: u8, payload: &V) -> Option<Vec<u8>> {
    let raw = serde_json::to_vec(payload).ok()?;
    if raw.len() > MAX {
        return None;
    }
    let mut out = vec![op, 1];
    if raw.len() >= 1024 {
        let mut z = ZlibEncoder::new(Vec::new(), Compression::fast());
        z.write_all(&raw).ok()?;
        let z = z.finish().ok()?;
        if z.len() < raw.len() && raw.len() <= z.len() * 32 {
            out[0] |= 128;
            out.extend(z);
            return Some(out);
        }
    }
    out.extend(raw);
    Some(out)
}
// Changed object keys, removed keys, and sparse array entries. The queue is addressed by sequence.
pub fn packet(old: Option<&V>, v: &V, resume: bool) -> Option<Vec<u8>> {
    let rev = validated(v)?;
    if let Some(prev) = old.filter(|p| {
        !resume
            && p["phase"] == v["phase"]
            && p["round"] == v["round"]
            && p["selfId"] == v["selfId"]
    }) {
        let base = validated(prev)?;
        if rev <= base {
            return None;
        }
        let mut set = Map::new();
        let mut del = Vec::new();
        let mut arrays = Map::new();
        for (k, x) in v.as_object()? {
            if prev.get(k) == Some(x) {
                continue;
            }
            let short = key(k, true)?;
            if matches!(k.as_str(), "players" | "cups" | "trickQueue") && prev[k].is_array() {
                let old = prev[k].as_array()?;
                let new = x.as_array()?;
                let shift = if k == "trickQueue" {
                    old.iter()
                        .position(|a| new.first().is_some_and(|b| a["sequence"] == b["sequence"]))
                        .unwrap_or(old.len())
                } else {
                    0
                };
                let mut diffs = vec![json!(shift), json!(new.len())];
                for (i, y) in new.iter().enumerate() {
                    if old.get(i + shift) != Some(y) {
                        diffs.push(json!([i, convert(y, true)?]))
                    }
                }
                arrays.insert(short, V::Array(diffs));
            } else {
                set.insert(short, convert(x, true)?);
            }
        }
        for k in prev.as_object()?.keys() {
            if v.get(k).is_none() {
                del.push(key(k, true)?)
            }
        }
        return frame(b'D', &json!([base, set, del, arrays]));
    }
    frame(if resume { b'R' } else { b'M' }, &convert(v, true)?)
}
pub fn unpack(old: Option<V>, b: &[u8]) -> Option<V> {
    if b.len() < 3 || b.len() > MAX + 2 || b[1] != 1 {
        return None;
    }
    let mut buf = Vec::new();
    let data = if b[0] & 128 != 0 {
        let mut z = ZlibDecoder::new(&b[2..]);
        z.by_ref()
            .take((MAX + 1) as u64)
            .read_to_end(&mut buf)
            .ok()?;
        if buf.len() < 1024 || buf.len() > (b.len() - 2) * 32 || z.total_in() != b.len() as u64 - 2
        {
            return None;
        }
        &buf[..]
    } else {
        &b[2..]
    };
    let val = parse(data)?;
    let v = match b[0] & 127 {
        b'M' | b'R' => convert(&val, false)?,
        b'D' => {
            let mut v = old?;
            let base = validated(&v)?;
            if val.as_array()?.len() != 4 || val[0] != base {
                return None;
            }
            let obj = v.as_object_mut()?;
            for k in val[2].as_array()? {
                obj.remove(&key(k.as_str()?, false)?)?;
            }
            for (k, x) in val[1].as_object()? {
                obj.insert(key(k, false)?, convert(x, false)?);
            }
            for (k, x) in val[3].as_object()? {
                let name = key(k, false)?;
                if !matches!(name.as_str(), "players" | "cups" | "trickQueue") {
                    return None;
                }
                let a = obj.get_mut(&name)?.as_array_mut()?;
                let diff = x.as_array()?;
                let shift = diff.first()?.as_u64()? as usize;
                let n = diff.get(1)?.as_u64()? as usize;
                if n > 32 || shift > a.len() {
                    return None;
                }
                a.drain(..shift);
                a.resize(n, V::Null);
                let mut used = 0u64;
                for d in &diff[2..] {
                    let i = d[0].as_u64()? as usize;
                    if i >= n || used & (1 << i) != 0 || d.as_array()?.len() != 2 {
                        return None;
                    }
                    used |= 1 << i;
                    a[i] = convert(&d[1], false)?;
                }
                if a.iter().any(|x| !x.is_object()) {
                    return None;
                }
            }
            if validated(&v)? <= base {
                return None;
            }
            v
        }
        _ => return None,
    };
    validated(&v)?;
    Some(v)
}
// Windows only. The relay never receives invitation secrets. Nonce = session prefix + ordered counter.
#[cfg(windows)]
fn private_frame(key_hex: &[u8], data: &[u8], seal: bool) -> Option<Vec<u8>> {
    use chacha20poly1305::{aead::Aead, KeyInit, XChaCha20Poly1305, XNonce};
    if key_hex.len() != 64 || data.len() <= 24 {
        return None;
    }
    let key = hex::decode(key_hex).ok()?;
    let cipher = XChaCha20Poly1305::new_from_slice(&key).ok()?;
    let (iv, b) = data.split_at(24);
    let nonce = XNonce::from_slice(iv);
    if seal {
        let mut frame = iv.to_vec();
        frame.extend(cipher.encrypt(nonce, b).ok()?);
        Some(frame)
    } else {
        cipher.decrypt(nonce, b).ok()
    }
}
#[cfg(all(test, windows))]
#[test]
fn private_authentication() {
    let key = [b'a'; 64];
    let mut p = vec![1; 24];
    p.extend(b"test");
    let mut frame = private_frame(&key, &p, true).unwrap();
    assert_eq!(private_frame(&key, &frame, false).unwrap(), b"test");
    assert!(private_frame(&[b'b'; 64], &frame, false).is_none());
    frame[26] ^= 1;
    assert!(private_frame(&key, &frame, false).is_none());
}
// The C caller owns the three buffers for the duration of this call.
#[no_mangle]
pub unsafe extern "C" fn jg_wire(
    op: u8,
    a: *const u8,
    n: usize,
    b: *const u8,
    m: usize,
    out: *mut u8,
) -> usize {
    if a.is_null() || b.is_null() || out.is_null() || n > MAX || m > MAX + 2 {
        return 0;
    }
    let a = slice::from_raw_parts(a, n);
    let b = slice::from_raw_parts(b, m);
    let res = std::panic::catch_unwind(|| -> Option<Vec<u8>> {
        match op {
            0 => Some(sign(a, b).into_bytes()),
            #[cfg(windows)]
            5 | 6 => private_frame(a, b, op == 5),
            1 => serde_json::to_vec(&unpack(parse(a), b)?).ok(),
            2 => serde_json::to_vec(&parse(b)?).ok(),
            3 | 4 => packet(parse(a).as_ref(), &parse(b)?, op == 4),
            _ => None,
        }
    });
    if let Ok(Some(data)) = res {
        if data.len() <= MAX {
            std::ptr::copy_nonoverlapping(data.as_ptr(), out, data.len());
            return data.len();
        }
    }
    0
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn duel_wire_roundtrip() {
        assert_eq!(key("4", true).as_deref(), Some("118"));
        assert_eq!(key("coinBalances", true).as_deref(), Some("119"));
        let mut v = json!({
            "version":1, "selfId":2, "settings":{"mode":"duel"},
            "players":[{"id":1,"name":"A","cards":0},{"id":2,"name":"B","cards":0}],
            "cups":[], "trickQueue":[], "local":{"cards":[]},
            "coinBalances":{"guest":0,"femme":0}, "discardReward":20
        });
        for phase in ["choose-menu", "review-menu", "choose-rule", "review-rule"] {
            v["phase"] = json!(phase);
            for resume in [false, true] {
                let frame = packet(None, &v, resume).unwrap();
                assert_eq!(unpack(None, &frame), Some(v.clone()));
            }
            v["settings"]["mode"] = json!("party");
            assert!(packet(None, &v, false).is_none());
            v["settings"]["mode"] = json!("duel");
        }
        v["phase"] = json!("unknown");
        assert!(packet(None, &v, false).is_none());
        v["phase"] = json!("act");
        v["unexpected"] = json!(true);
        assert!(packet(None, &v, false).is_none());
    }
    #[test]
    fn rejects() {
        for x in [
            r#"{"a":1,"\u0061":2}"#,
            r#"{"a":1,"a":2}"#,
            "[[[[[[[[[[[[[[[[[0]]]]]]]]]]]]]]]]]",
            "1.2",
            "2147483648",
            "true false",
        ] {
            assert!(parse(x.as_bytes()).is_none())
        }
        assert!(convert(&json!({"999":2}), false).is_none());
        let mut z = ZlibEncoder::new(Vec::new(), Compression::best());
        z.write_all(&vec![b' '; MAX * 2]).unwrap();
        let mut f = vec![b'M' | 128, 1];
        f.extend(z.finish().unwrap());
        assert!(unpack(None, &f).is_none());
    }
}
