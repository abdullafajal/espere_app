package com.example.espere_app.auth

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * The login token for the native parts that work without Flutter running (the Quick Add
 * home-screen widget sends a saved entry straight to the server).
 *
 * Flutter keeps the token in flutter_secure_storage; this is a mirror Flutter writes through the
 * "com.example.espere_app/secure_token" channel. It is encrypted with AES-GCM under a key kept in
 * the Android Keystore (never leaves the phone), in its own prefs file that is left out of
 * backups. Anything that goes wrong reads as "no token", never a crash.
 */
object SecureToken {
    private const val CHANNEL = "com.example.espere_app/secure_token"
    const val PREFS = "espere_secure_token"
    private const val KEY_ALIAS = "espere_token_key"
    private const val VALUE = "token"
    private const val IV = "iv"

    fun register(context: Context, messenger: BinaryMessenger) {
        val app = context.applicationContext
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "set" -> {
                    val token = call.argument<String>("token")
                    result.success(if (token.isNullOrEmpty()) clear(app) else write(app, token))
                }
                "clear" -> result.success(clear(app))
                else -> result.notImplemented()
            }
        }
    }

    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return gen.generateKey()
    }

    fun write(context: Context, token: String): Boolean = try {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val sealed = cipher.doFinal(token.toByteArray(Charsets.UTF_8))
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString(VALUE, Base64.encodeToString(sealed, Base64.NO_WRAP))
            .putString(IV, Base64.encodeToString(cipher.iv, Base64.NO_WRAP))
            .commit()
    } catch (_: Exception) {
        false
    }

    /** The token, or null when there is none or it can't be read. */
    fun read(context: Context): String? = try {
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val sealed = p.getString(VALUE, null)
        val iv = p.getString(IV, null)
        if (sealed == null || iv == null) {
            null
        } else {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, Base64.decode(iv, Base64.NO_WRAP)))
            String(cipher.doFinal(Base64.decode(sealed, Base64.NO_WRAP)), Charsets.UTF_8).ifEmpty { null }
        }
    } catch (_: Exception) {
        null
    }

    fun clear(context: Context): Boolean = try {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().clear().commit()
    } catch (_: Exception) {
        false
    }
}
