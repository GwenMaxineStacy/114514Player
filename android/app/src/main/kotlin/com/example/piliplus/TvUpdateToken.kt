package com.example.piliplus

import android.app.Activity
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlin.concurrent.thread

internal class TvUpdateToken(private val activity: Activity) {
    private val prefs = activity.getSharedPreferences("tv_update_auth", Activity.MODE_PRIVATE)
    private val alias = "pilitv.github.release"

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        val spec = KeyGenParameterSpec.Builder(
            alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        ).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            .apply { init(spec) }.generateKey()
    }

    @Synchronized
    private fun access(value: String?): String? {
        if (value == "") {
            check(prefs.edit().clear().commit())
            return null
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        if (value != null) {
            cipher.init(Cipher.ENCRYPT_MODE, key())
            val encrypted = cipher.doFinal(value.toByteArray())
            check(prefs.edit()
                .putString("iv", Base64.encodeToString(cipher.iv, Base64.NO_WRAP))
                .putString("token", Base64.encodeToString(encrypted, Base64.NO_WRAP))
                .commit())
            return null
        }
        val encoded = prefs.getString("token", null) ?: return null
        val iv = Base64.decode(prefs.getString("iv", null)!!, Base64.NO_WRAP)
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, iv))
        return String(cipher.doFinal(Base64.decode(encoded, Base64.NO_WRAP)))
    }

    fun handle(value: String?, result: MethodChannel.Result) {
        thread(name = "PiliTV update credentials") {
            val outcome = runCatching { access(value) }
            activity.runOnUiThread {
                outcome.fold(
                    onSuccess = { result.success(it) },
                    onFailure = { result.error("keystore", "Token storage unavailable", null) }
                )
            }
        }
    }
}
