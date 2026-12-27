package io.github.quentinemusee.zeni.widget

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Keeps what the widget shows, to draw it again on another day or in another
 * size. Encrypted, as the cache of the app is.
 */
class WidgetStore(context: Context) {
    private val file = File(context.noBackupFilesDir, "home_widget")

    /** The keys that never leave the secure part of the phone. */
    private val keys by lazy { KeyStore.getInstance(PHONE).apply { load(null) } }

    /** Null when nothing is kept, or nothing that can be read. */
    fun read(): String? = try {
        val bytes = file.readBytes()
        val cipher = Cipher.getInstance(ALGORITHM)
        val start = GCMParameterSpec(TAG_BITS, bytes, 0, TEXT_AT)
        cipher.init(Cipher.DECRYPT_MODE, key(), start)
        String(cipher.doFinal(bytes, TEXT_AT, bytes.size - TEXT_AT))
    } catch (e: Exception) {
        null
    }

    fun write(text: String) {
        // What it kept may have to be hidden by now: it never comes back.
        clear()
        try {
            file.writeBytes(encrypt(text))
        } catch (e: Exception) {
            clear()
        }
    }

    fun clear() {
        file.delete()
    }

    private fun encrypt(text: String): ByteArray = try {
        encryptOnce(text)
    } catch (e: Exception) {
        // The phone lost its key, or can no longer use it.
        keys.deleteEntry(KEY)
        encryptOnce(text)
    }

    private fun encryptOnce(text: String): ByteArray {
        val cipher = Cipher.getInstance(ALGORITHM)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        return cipher.iv + cipher.doFinal(text.toByteArray())
    }

    private fun key(): SecretKey = keys.getKey(KEY, null) as SecretKey? ?: createKey()

    private fun createKey(): SecretKey {
        val purposes = KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, PHONE)
        generator.init(
            KeyGenParameterSpec.Builder(KEY, purposes)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return generator.generateKey()
    }

    private companion object {
        const val PHONE = "AndroidKeyStore"
        const val KEY = "home_widget"
        const val ALGORITHM = "AES/GCM/NoPadding"
        const val TAG_BITS = 128

        /** After the vector, which is never twice the same. */
        const val TEXT_AT = 12
    }
}
