package io.github.quentinemusee.zeni.widget

import android.security.keystore.KeyGenParameterSpec
import java.io.InputStream
import java.io.OutputStream
import java.security.Key
import java.security.KeyStoreSpi
import java.security.Provider
import java.security.ProviderException
import java.security.SecureRandom
import java.security.Security
import java.security.cert.Certificate
import java.security.spec.AlgorithmParameterSpec
import java.util.Collections
import java.util.Date
import java.util.Enumeration
import javax.crypto.KeyGenerator
import javax.crypto.KeyGeneratorSpi
import javax.crypto.SecretKey
import org.junit.rules.ExternalResource

/** The part of a phone that keeps the keys, which Robolectric has not. */
class PhoneKeys : ExternalResource() {
    override fun before() {
        keys.clear()
        accept()
        Security.addProvider(FakeProvider())
    }

    override fun after() = Security.removeProvider(NAME)

    /** What a reset of the lock of the phone may do. */
    fun lose() = keys.clear()

    /** Has the phone give no key, neither the one it has nor a new one. */
    fun refuse() {
        refuses = true
    }

    fun accept() {
        refuses = false
    }

    private class FakeProvider : Provider(NAME, 1.0, "") {
        init {
            put("KeyStore.$NAME", Store::class.java.name)
            put("KeyGenerator.AES", Generator::class.java.name)
        }
    }

    class Generator : KeyGeneratorSpi() {
        private lateinit var alias: String

        override fun engineInit(spec: AlgorithmParameterSpec, random: SecureRandom?) {
            alias = (spec as KeyGenParameterSpec).keystoreAlias
        }

        override fun engineGenerateKey(): SecretKey = ifAccepted {
            KeyGenerator.getInstance("AES", "SunJCE").apply { init(256) }.generateKey()
                .also { keys[alias] = it }
        }

        override fun engineInit(random: SecureRandom?) = error("Without a name")

        override fun engineInit(size: Int, random: SecureRandom?) = error("Without a name")
    }

    class Store : KeyStoreSpi() {
        override fun engineLoad(stream: InputStream?, password: CharArray?) = Unit

        override fun engineGetKey(alias: String, password: CharArray?): Key? =
            ifAccepted { keys[alias] }

        override fun engineDeleteEntry(alias: String) {
            keys.remove(alias)
        }

        override fun engineAliases(): Enumeration<String> = Collections.enumeration(keys.keys)

        override fun engineContainsAlias(alias: String) = alias in keys

        override fun engineSize() = keys.size

        override fun engineIsKeyEntry(alias: String) = alias in keys

        override fun engineIsCertificateEntry(alias: String) = false

        override fun engineGetCertificateChain(alias: String): Array<Certificate>? = null

        override fun engineGetCertificate(alias: String): Certificate? = null

        override fun engineGetCertificateAlias(certificate: Certificate): String? = null

        override fun engineGetCreationDate(alias: String): Date? = null

        override fun engineSetKeyEntry(
            alias: String,
            key: Key,
            password: CharArray?,
            chain: Array<out Certificate>?,
        ) = error("Never imported")

        override fun engineSetKeyEntry(
            alias: String,
            key: ByteArray,
            chain: Array<out Certificate>?,
        ) = error("Never imported")

        override fun engineSetCertificateEntry(alias: String, certificate: Certificate) =
            error("Never imported")

        override fun engineStore(stream: OutputStream?, password: CharArray?) =
            error("Never exported")
    }

    private companion object {
        const val NAME = "AndroidKeyStore"

        val keys = mutableMapOf<String, SecretKey>()

        var refuses = false

        fun <T> ifAccepted(give: () -> T): T =
            if (refuses) throw ProviderException("The phone is locked") else give()
    }
}
