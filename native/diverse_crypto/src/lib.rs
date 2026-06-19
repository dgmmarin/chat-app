//! Hybrid post-quantum key agreement (the core of PQXDH) over a C ABI.
//!
//! Classical X25519 Diffie–Hellman is combined with an ML-KEM-768 (Kyber)
//! encapsulation via HKDF-SHA256, yielding a shared key that is secure as long
//! as *either* primitive holds. This is the piece `FakeCryptoService` cannot do:
//! two parties derive the *same* key from each other's public material without a
//! pre-shared secret. AEAD (ChaCha20-Poly1305) uses that key.
//!
//! This is a spike: one-shot handshake, no Double Ratchet yet. The C ABI is
//! deliberately buffer-oriented (caller-allocated, fixed sizes) so `dart:ffi`
//! binding stays trivial.

use chacha20poly1305::aead::{Aead, KeyInit};
use chacha20poly1305::{ChaCha20Poly1305, Nonce};
use hkdf::Hkdf;
use ml_kem::kem::{Decapsulate, Encapsulate};
use ml_kem::{EncodedSizeUser, KemCore, MlKem768};
use rand_core::{OsRng, RngCore};
use sha2::Sha256;
use x25519_dalek::{PublicKey, StaticSecret};

// ── Public, ABI-stable sizes (bytes). Mirrored in the Dart binding. ──────────
pub const X25519_LEN: usize = 32;
pub const MLKEM_EK_LEN: usize = 1184; // ML-KEM-768 encapsulation (public) key
pub const MLKEM_DK_LEN: usize = 2400; // ML-KEM-768 decapsulation (secret) key
pub const MLKEM_CT_LEN: usize = 1088; // ML-KEM-768 ciphertext
pub const SHARED_LEN: usize = 32; // derived session key
pub const AEAD_OVERHEAD: usize = 12 + 16; // nonce + Poly1305 tag

const OK: i32 = 0;
const ERR_NULL: i32 = -1;
const ERR_KEM: i32 = -2;
const ERR_AEAD: i32 = -3;
const ERR_BUF: i32 = -4;

type Ek = <MlKem768 as KemCore>::EncapsulationKey;
type Dk = <MlKem768 as KemCore>::DecapsulationKey;

/// # Safety: all pointers must be non-null and point to buffers of the documented length.
unsafe fn slice<'a>(p: *const u8, len: usize) -> Option<&'a [u8]> {
    if p.is_null() {
        None
    } else {
        Some(std::slice::from_raw_parts(p, len))
    }
}
unsafe fn slice_mut<'a>(p: *mut u8, len: usize) -> Option<&'a mut [u8]> {
    if p.is_null() {
        None
    } else {
        Some(std::slice::from_raw_parts_mut(p, len))
    }
}

fn derive(dh: &[u8], kem_ss: &[u8]) -> [u8; SHARED_LEN] {
    let mut ikm = Vec::with_capacity(dh.len() + kem_ss.len());
    ikm.extend_from_slice(dh);
    ikm.extend_from_slice(kem_ss);
    let hk = Hkdf::<Sha256>::new(None, &ikm);
    let mut okm = [0u8; SHARED_LEN];
    hk.expand(b"diverse-pqxdh-hybrid-v1", &mut okm)
        .expect("32 is a valid HKDF length");
    okm
}

/// Generate an X25519 keypair. `out_priv`/`out_pub` are 32 bytes each.
#[no_mangle]
pub extern "C" fn dc_x25519_keypair(out_priv: *mut u8, out_pub: *mut u8) -> i32 {
    let (sk, pk) = unsafe {
        match (slice_mut(out_priv, X25519_LEN), slice_mut(out_pub, X25519_LEN)) {
            (Some(a), Some(b)) => (a, b),
            _ => return ERR_NULL,
        }
    };
    let secret = StaticSecret::random_from_rng(OsRng);
    let public = PublicKey::from(&secret);
    sk.copy_from_slice(&secret.to_bytes());
    pk.copy_from_slice(public.as_bytes());
    OK
}

/// Generate an ML-KEM-768 keypair. `out_dk` is 2400 bytes, `out_ek` is 1184 bytes.
#[no_mangle]
pub extern "C" fn dc_mlkem_keypair(out_dk: *mut u8, out_ek: *mut u8) -> i32 {
    let (dk_buf, ek_buf) = unsafe {
        match (slice_mut(out_dk, MLKEM_DK_LEN), slice_mut(out_ek, MLKEM_EK_LEN)) {
            (Some(a), Some(b)) => (a, b),
            _ => return ERR_NULL,
        }
    };
    let (dk, ek) = MlKem768::generate(&mut OsRng);
    dk_buf.copy_from_slice(dk.as_bytes().as_slice());
    ek_buf.copy_from_slice(ek.as_bytes().as_slice());
    OK
}

/// Initiator (Alice): given the responder's X25519 public key and ML-KEM
/// encapsulation key, produce an ephemeral X25519 public key, an ML-KEM
/// ciphertext, and the derived 32-byte shared key.
#[no_mangle]
pub extern "C" fn dc_initiator(
    peer_x_pub: *const u8,
    peer_ek: *const u8,
    out_eph_pub: *mut u8,
    out_ct: *mut u8,
    out_key: *mut u8,
) -> i32 {
    unsafe {
        let peer_x = match slice(peer_x_pub, X25519_LEN) {
            Some(s) => s,
            None => return ERR_NULL,
        };
        let ek_bytes = match slice(peer_ek, MLKEM_EK_LEN) {
            Some(s) => s,
            None => return ERR_NULL,
        };
        let (eph_out, ct_out, key_out) = match (
            slice_mut(out_eph_pub, X25519_LEN),
            slice_mut(out_ct, MLKEM_CT_LEN),
            slice_mut(out_key, SHARED_LEN),
        ) {
            (Some(a), Some(b), Some(c)) => (a, b, c),
            _ => return ERR_NULL,
        };

        // Classical X25519 DH with a fresh ephemeral.
        let eph = StaticSecret::random_from_rng(OsRng);
        let mut peer = [0u8; X25519_LEN];
        peer.copy_from_slice(peer_x);
        let dh = eph.diffie_hellman(&PublicKey::from(peer));

        // Post-quantum encapsulation against the peer's ML-KEM key.
        let mut ek_fixed = [0u8; MLKEM_EK_LEN];
        ek_fixed.copy_from_slice(ek_bytes);
        let ek = Ek::from_bytes((&ek_fixed).into());
        let (ct, kem_ss) = match ek.encapsulate(&mut OsRng) {
            Ok(v) => v,
            Err(_) => return ERR_KEM,
        };

        let key = derive(dh.as_bytes(), kem_ss.as_slice());
        eph_out.copy_from_slice(PublicKey::from(&eph).as_bytes());
        ct_out.copy_from_slice(ct.as_slice());
        key_out.copy_from_slice(&key);
        OK
    }
}

/// Responder (Bob): given his own X25519 secret and ML-KEM decapsulation key,
/// plus the initiator's ephemeral public key and ML-KEM ciphertext, derive the
/// same 32-byte shared key.
#[no_mangle]
pub extern "C" fn dc_responder(
    my_x_priv: *const u8,
    my_dk: *const u8,
    peer_eph_pub: *const u8,
    ct: *const u8,
    out_key: *mut u8,
) -> i32 {
    unsafe {
        let x_priv = match slice(my_x_priv, X25519_LEN) {
            Some(s) => s,
            None => return ERR_NULL,
        };
        let dk_bytes = match slice(my_dk, MLKEM_DK_LEN) {
            Some(s) => s,
            None => return ERR_NULL,
        };
        let eph = match slice(peer_eph_pub, X25519_LEN) {
            Some(s) => s,
            None => return ERR_NULL,
        };
        let ct_bytes = match slice(ct, MLKEM_CT_LEN) {
            Some(s) => s,
            None => return ERR_NULL,
        };
        let key_out = match slice_mut(out_key, SHARED_LEN) {
            Some(s) => s,
            None => return ERR_NULL,
        };

        let mut sk = [0u8; X25519_LEN];
        sk.copy_from_slice(x_priv);
        let mut peer = [0u8; X25519_LEN];
        peer.copy_from_slice(eph);
        let dh = StaticSecret::from(sk).diffie_hellman(&PublicKey::from(peer));

        let mut dk_fixed = [0u8; MLKEM_DK_LEN];
        dk_fixed.copy_from_slice(dk_bytes);
        let dk = Dk::from_bytes((&dk_fixed).into());
        let mut ct_fixed = [0u8; MLKEM_CT_LEN];
        ct_fixed.copy_from_slice(ct_bytes);
        let kem_ss = match dk.decapsulate((&ct_fixed).into()) {
            Ok(v) => v,
            Err(_) => return ERR_KEM,
        };

        let key = derive(dh.as_bytes(), kem_ss.as_slice());
        key_out.copy_from_slice(&key);
        OK
    }
}

/// AEAD-encrypt with a 32-byte key. Output layout: nonce(12) || ciphertext || tag(16).
/// `out_len` receives the number of bytes written; `out_cap` must be >= pt_len + 28.
#[no_mangle]
pub extern "C" fn dc_aead_encrypt(
    key: *const u8,
    pt: *const u8,
    pt_len: usize,
    out: *mut u8,
    out_cap: usize,
    out_len: *mut usize,
) -> i32 {
    unsafe {
        let key = match slice(key, SHARED_LEN) {
            Some(s) => s,
            None => return ERR_NULL,
        };
        let plaintext = match slice(pt, pt_len) {
            Some(s) => s,
            None => return ERR_NULL,
        };
        if out.is_null() || out_len.is_null() {
            return ERR_NULL;
        }
        let need = pt_len + AEAD_OVERHEAD;
        if out_cap < need {
            return ERR_BUF;
        }
        let cipher = ChaCha20Poly1305::new(key.into());
        let mut nonce = [0u8; 12];
        OsRng.fill_bytes(&mut nonce);
        let ct = match cipher.encrypt(Nonce::from_slice(&nonce), plaintext) {
            Ok(v) => v,
            Err(_) => return ERR_AEAD,
        };
        let dst = std::slice::from_raw_parts_mut(out, need);
        dst[..12].copy_from_slice(&nonce);
        dst[12..].copy_from_slice(&ct);
        *out_len = need;
        OK
    }
}

/// AEAD-decrypt the nonce(12)||ciphertext||tag layout. `out_cap` must be >= ct_len - 28.
#[no_mangle]
pub extern "C" fn dc_aead_decrypt(
    key: *const u8,
    input: *const u8,
    in_len: usize,
    out: *mut u8,
    out_cap: usize,
    out_len: *mut usize,
) -> i32 {
    unsafe {
        let key = match slice(key, SHARED_LEN) {
            Some(s) => s,
            None => return ERR_NULL,
        };
        let blob = match slice(input, in_len) {
            Some(s) => s,
            None => return ERR_NULL,
        };
        if out.is_null() || out_len.is_null() || in_len < AEAD_OVERHEAD {
            return ERR_BUF;
        }
        let cipher = ChaCha20Poly1305::new(key.into());
        let pt = match cipher.decrypt(Nonce::from_slice(&blob[..12]), &blob[12..]) {
            Ok(v) => v,
            Err(_) => return ERR_AEAD,
        };
        if out_cap < pt.len() {
            return ERR_BUF;
        }
        std::slice::from_raw_parts_mut(out, pt.len()).copy_from_slice(&pt);
        *out_len = pt.len();
        OK
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hybrid_handshake_round_trip() {
        // Bob's long-term-ish material.
        let (mut bx_priv, mut bx_pub) = ([0u8; 32], [0u8; 32]);
        assert_eq!(dc_x25519_keypair(bx_priv.as_mut_ptr(), bx_pub.as_mut_ptr()), OK);
        let (mut bdk, mut bek) = ([0u8; MLKEM_DK_LEN], [0u8; MLKEM_EK_LEN]);
        assert_eq!(dc_mlkem_keypair(bdk.as_mut_ptr(), bek.as_mut_ptr()), OK);

        // Alice initiates against Bob's published keys.
        let (mut eph, mut ct, mut akey) = ([0u8; 32], [0u8; MLKEM_CT_LEN], [0u8; 32]);
        assert_eq!(
            dc_initiator(
                bx_pub.as_ptr(),
                bek.as_ptr(),
                eph.as_mut_ptr(),
                ct.as_mut_ptr(),
                akey.as_mut_ptr()
            ),
            OK
        );

        // Bob responds and must derive the SAME key.
        let mut bkey = [0u8; 32];
        assert_eq!(
            dc_responder(
                bx_priv.as_ptr(),
                bdk.as_ptr(),
                eph.as_ptr(),
                ct.as_ptr(),
                bkey.as_mut_ptr()
            ),
            OK
        );
        assert_eq!(akey, bkey, "hybrid shared keys must match across parties");

        // And a message must round-trip under that key.
        let msg = b"Hello-Bob-this-is-Alice-via-PQ-E2EE";
        let mut enc = vec![0u8; msg.len() + AEAD_OVERHEAD];
        let mut enc_len = 0usize;
        assert_eq!(
            dc_aead_encrypt(akey.as_ptr(), msg.as_ptr(), msg.len(), enc.as_mut_ptr(), enc.len(), &mut enc_len),
            OK
        );
        let mut dec = vec![0u8; enc_len];
        let mut dec_len = 0usize;
        assert_eq!(
            dc_aead_decrypt(bkey.as_ptr(), enc.as_ptr(), enc_len, dec.as_mut_ptr(), dec.len(), &mut dec_len),
            OK
        );
        assert_eq!(&dec[..dec_len], msg);
    }
}
