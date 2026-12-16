package com.laine.app

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Optional fingerprint / face unlock for the REAL vault only.
 *
 * Enrolling wraps the real vault's database key with an Android Keystore AES-GCM key that can
 * only be used after a strong biometric check (and is invalidated if new biometrics are added).
 * Unlocking unwraps it inside a BiometricPrompt crypto operation. The decoy vault is never
 * involved, so using biometrics reveals nothing about whether a decoy exists.
 */
class Biometrics(private val activity: FragmentActivity) {
    private val alias = "laine_biometric_v1"

    fun available(): Boolean =
        BiometricManager.from(activity).canAuthenticate(BIOMETRIC_STRONG) == BiometricManager.BIOMETRIC_SUCCESS

    private fun keyStore(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun newKey(): SecretKey {
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setUserAuthenticationRequired(true)
                .setInvalidatedByBiometricEnrollment(true)
                .build(),
        )
        return gen.generateKey()
    }

    fun clear() {
        try {
            keyStore().deleteEntry(alias)
        } catch (e: Exception) {
            // Nothing stored.
        }
    }

    private fun prompt(cipher: Cipher, title: String, onOk: (Cipher) -> Unit, result: MethodChannel.Result) {
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setSubtitle("Or use your PIN")
            .setNegativeButtonText("Use PIN")
            .setAllowedAuthenticators(BIOMETRIC_STRONG)
            .build()
        val callback = object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult) {
                val c = r.cryptoObject?.cipher
                if (c == null) result.error("no_cipher", "Missing cipher", null) else onOk(c)
            }

            override fun onAuthenticationError(code: Int, msg: CharSequence) {
                // Cancelled, "Use PIN", lockout: the keypad stays right there.
                result.success(null)
            }
        }
        BiometricPrompt(activity, ContextCompat.getMainExecutor(activity), callback)
            .authenticate(info, BiometricPrompt.CryptoObject(cipher))
    }

    /** Wraps [keyHex]; returns {"iv","ct"} (Base64) or null if cancelled. */
    fun enroll(keyHex: String, result: MethodChannel.Result) {
        clear()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, newKey()) }
        prompt(cipher, "Turn on fingerprint or face unlock", { c ->
            try {
                val ct = c.doFinal(keyHex.toByteArray(Charsets.UTF_8))
                result.success(
                    mapOf(
                        "iv" to Base64.encodeToString(c.iv, Base64.NO_WRAP),
                        "ct" to Base64.encodeToString(ct, Base64.NO_WRAP),
                    ),
                )
            } catch (e: Exception) {
                result.error("enroll_failed", e.message, null)
            }
        }, result)
    }

    /** Unwraps the real vault key; returns the key hex, null if cancelled, or error "invalidated". */
    fun unlock(ivB64: String, ctB64: String, result: MethodChannel.Result) {
        val key = (keyStore().getEntry(alias, null) as? KeyStore.SecretKeyEntry)?.secretKey
        if (key == null) {
            result.error("invalidated", "No biometric key", null)
            return
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        try {
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, Base64.decode(ivB64, Base64.NO_WRAP)))
        } catch (e: KeyPermanentlyInvalidatedException) {
            clear()
            result.error("invalidated", "Biometrics changed", null)
            return
        }
        prompt(cipher, "Unlock", { c ->
            try {
                result.success(String(c.doFinal(Base64.decode(ctB64, Base64.NO_WRAP)), Charsets.UTF_8))
            } catch (e: Exception) {
                result.error("unlock_failed", e.message, null)
            }
        }, result)
    }
}
