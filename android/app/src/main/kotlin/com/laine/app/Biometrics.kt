package com.laine.app

import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.security.keystore.StrongBoxUnavailableException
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
    private val legacyAlias = "laine_biometric_v1"
    private val aliasPrefix = "laine_biometric_v1_"

    fun available(): Boolean =
        BiometricManager.from(activity).canAuthenticate(BIOMETRIC_STRONG) == BiometricManager.BIOMETRIC_SUCCESS

    private fun keyStore(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun buildSpec(alias: String, strongBox: Boolean): KeyGenParameterSpec {
        val builder = KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setInvalidatedByBiometricEnrollment(true)
        if (Build.VERSION.SDK_INT >= 30) {
            builder.setUserAuthenticationParameters(0, KeyProperties.AUTH_BIOMETRIC_STRONG)
        } else {
            @Suppress("DEPRECATION")
            builder.setUserAuthenticationRequired(true)
        }
        if (strongBox && Build.VERSION.SDK_INT >= 28) {
            builder.setIsStrongBoxBacked(true)
        }
        return builder.build()
    }

    private fun newKey(alias: String): SecretKey {
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        if (Build.VERSION.SDK_INT >= 28) {
            try {
                gen.init(buildSpec(alias, strongBox = true))
                return gen.generateKey()
            } catch (_: StrongBoxUnavailableException) {
                // Fall back cleanly to TEE-backed AndroidKeyStore.
            } catch (_: Exception) {
                // Some OEMs throw ProviderException when StrongBox does not support biometric-bound AES-GCM.
            }
        }
        gen.init(buildSpec(alias, strongBox = false))
        return gen.generateKey()
    }

    private fun deleteAlias(alias: String) {
        try {
            keyStore().deleteEntry(alias)
        } catch (_: Exception) {
            // Nothing stored.
        }
    }

    fun clear(exceptAlias: String? = null) {
        try {
            val ks = keyStore()
            val aliases = ks.aliases().toList()
            for (a in aliases) {
                if (a != exceptAlias && (a == legacyAlias || a.startsWith(aliasPrefix))) {
                    ks.deleteEntry(a)
                }
            }
        } catch (_: Exception) {
            // Nothing stored.
        }
    }

    private fun prompt(
        cipher: Cipher,
        title: String,
        onOk: (Cipher) -> Unit,
        onCancelOrError: () -> Unit,
        result: MethodChannel.Result,
    ) {
        val info = BiometricPrompt.PromptInfo.Builder()
            .setTitle(title)
            .setSubtitle("Or use your PIN")
            .setNegativeButtonText("Use PIN")
            .setAllowedAuthenticators(BIOMETRIC_STRONG)
            .build()
        val callback = object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult) {
                val c = r.cryptoObject?.cipher
                if (c == null) {
                    onCancelOrError()
                    result.error("no_cipher", "Missing cipher", null)
                } else {
                    onOk(c)
                }
            }

            override fun onAuthenticationError(code: Int, msg: CharSequence) {
                onCancelOrError()
                when (code) {
                    BiometricPrompt.ERROR_NEGATIVE_BUTTON,
                    BiometricPrompt.ERROR_USER_CANCELED,
                    BiometricPrompt.ERROR_CANCELED,
                    -> result.success(null)
                    BiometricPrompt.ERROR_LOCKOUT,
                    BiometricPrompt.ERROR_LOCKOUT_PERMANENT,
                    -> result.error("lockout", "Too many biometric attempts", null)
                    BiometricPrompt.ERROR_HW_UNAVAILABLE,
                    BiometricPrompt.ERROR_NO_BIOMETRICS,
                    BiometricPrompt.ERROR_HW_NOT_PRESENT,
                    -> result.error("unavailable", "Biometrics unavailable", null)
                    else -> result.error("auth_error", "Biometric check failed", null)
                }
            }
        }
        BiometricPrompt(activity, ContextCompat.getMainExecutor(activity), callback)
            .authenticate(info, BiometricPrompt.CryptoObject(cipher))
    }

    /** Wraps [keyHex] under a staged key; deletes old keys only after success. */
    fun enroll(keyHex: String, result: MethodChannel.Result) {
        val stagedAlias = "$aliasPrefix${System.currentTimeMillis()}"
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, newKey(stagedAlias)) }
        prompt(
            cipher = cipher,
            title = "Turn on fingerprint or face unlock",
            onOk = { c ->
                try {
                    val ct = c.doFinal(keyHex.toByteArray(Charsets.UTF_8))
                    clear(exceptAlias = stagedAlias)
                    result.success(
                        mapOf(
                            "iv" to Base64.encodeToString(c.iv, Base64.NO_WRAP),
                            "ct" to Base64.encodeToString(ct, Base64.NO_WRAP),
                            "alias" to stagedAlias,
                        ),
                    )
                } catch (e: Exception) {
                    deleteAlias(stagedAlias)
                    result.error("enroll_failed", e.message, null)
                }
            },
            onCancelOrError = { deleteAlias(stagedAlias) },
            result = result,
        )
    }

    /** Unwraps the real vault key; returns key hex, null if cancelled, or typed error code. */
    fun unlock(ivB64: String, ctB64: String, aliasArg: String?, result: MethodChannel.Result) {
        val targetAlias = if (aliasArg.isNullOrBlank()) legacyAlias else aliasArg
        val key = (keyStore().getEntry(targetAlias, null) as? KeyStore.SecretKeyEntry)?.secretKey
        if (key == null) {
            result.error("invalidated", "No biometric key", null)
            return
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        try {
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, Base64.decode(ivB64, Base64.NO_WRAP)))
        } catch (_: KeyPermanentlyInvalidatedException) {
            clear()
            result.error("invalidated", "Biometrics changed", null)
            return
        }
        prompt(
            cipher = cipher,
            title = "Unlock",
            onOk = { c ->
                try {
                    result.success(String(c.doFinal(Base64.decode(ctB64, Base64.NO_WRAP)), Charsets.UTF_8))
                } catch (e: Exception) {
                    result.error("unlock_failed", e.message, null)
                }
            },
            onCancelOrError = {},
            result = result,
        )
    }
}
