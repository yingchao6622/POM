package dev.pom.core

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties.*
import android.util.Base64
import java.security.KeyStore
import javax.crypto.*
import javax.crypto.spec.GCMParameterSpec
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString

@Serializable
class Settings(val address: String = "http://10.0.2.2:8080", val token: String = "")

enum class StylePreset(val key: String, val label: String) {
    UNIFI("unifi", "UniFi 深海玻璃"),
    LINEAR("linear", "Linear 极简工程"),
    BENTO("bento", "Bento 便当盒"),
    ZASHBOARD("zashboard", "Zashboard 极客"),
    INDUSTRIAL("industrial", "工业高对比");

    companion object {
        fun parse(key: String?) = entries.find { it.key == key } ?: UNIFI
    }
}

enum class Appearance(val key: String, val label: String) {
    SYSTEM("system", "跟随系统"), LIGHT("light", "浅色"), DARK("dark", "深色");

    companion object {
        fun parse(key: String?) = entries.find { it.key == key || it.label == key } ?: SYSTEM
    }
}

class SettingsStore internal constructor(private val prefs: android.content.SharedPreferences) {
    constructor(context: Context) : this(context.getSharedPreferences("pom", Context.MODE_PRIVATE))
    private val alias = "pom.connection"
    var style: StylePreset
        get() = StylePreset.parse(prefs.getString("style", null))
        set(value) { prefs.edit().putString("style", value.key).apply() }

    var appearance: Appearance
        get() = Appearance.parse(prefs.getString("appearance", null) ?: prefs.getString("theme", null))
        set(value) { prefs.edit().putString("appearance", value.key).apply() }

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        return store.getKey(alias, null) as? SecretKey ?:
            KeyGenerator.getInstance(KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
                init(KeyGenParameterSpec.Builder(alias, PURPOSE_ENCRYPT or PURPOSE_DECRYPT)
                    .setBlockModes(BLOCK_MODE_GCM).setEncryptionPaddings(ENCRYPTION_PADDING_NONE)
                    .setKeySize(256).build())
            }.generateKey()
    }

    fun load(): Settings? {
        val raw = prefs.getString("connection", null) ?: return null
        val bytes = Base64.decode(raw, Base64.NO_WRAP)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, 12))
        return codec.decodeFromString<Settings>(cipher.doFinal(bytes, 12, bytes.size - 12).decodeToString())
    }

    fun save(value: Settings) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val data = cipher.iv + cipher.doFinal(codec.encodeToString(value).encodeToByteArray())
        check(prefs.edit().putString("connection", Base64.encodeToString(data, Base64.NO_WRAP)).commit())
    }
}
