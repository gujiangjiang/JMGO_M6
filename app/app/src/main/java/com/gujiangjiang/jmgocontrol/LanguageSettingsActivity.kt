package com.gujiangjiang.jmgocontrol

import android.os.Bundle
import android.view.inputmethod.InputMethodInfo
import android.view.inputmethod.InputMethodManager
import android.widget.Toast
import androidx.appcompat.app.AlertDialog
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.core.SettingApi
import com.gujiangjiang.jmgocontrol.databinding.ActivitySettingsSimpleBinding
import com.gujiangjiang.jmgocontrol.ui.RowBuilder

/**
 * 语言和输入法（对应官方桌面「语言和输入法」）。
 * - 语言：SettingApi.setLanguageCommen(lang, country)（事务码 1）
 * - 输入法：列出系统输入法并 SettingApi.setInputMethod(pkg)（事务码 9）
 */
class LanguageSettingsActivity : BaseActivity() {

    private lateinit var b: ActivitySettingsSimpleBinding
    private var conn: android.content.ServiceConnection? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        b = ActivitySettingsSimpleBinding.inflate(layoutInflater)
        setContentView(b.root)
        b.title.text = getString(R.string.sys_lang)

        val rows = RowBuilder(this, b.container)
        rows.addRow(R.drawable.ic_speaker, getString(R.string.lang_set), null, null, onClick = {
            showLangDialog()
        })
        rows.addRow(R.drawable.ic_keyboard, getString(R.string.ime_set), null, null, onClick = {
            showImeDialog()
        })
    }

    private fun withSetting(onReady: (SettingApi?) -> Unit) {
        conn = SettingApi.bind(this) { api -> onReady(api) }
    }

    private fun showLangDialog() {
        val pairs = listOf(
            "zh" to "CN",
            "zh" to "TW",
            "en" to "US"
        )
        val labels = arrayOf("简体中文", "繁體中文", "English")
        AlertDialog.Builder(this)
            .setTitle(R.string.lang_set)
            .setItems(labels) { _, which ->
                val (l, c) = pairs[which]
                withSetting { api ->
                    api?.setLanguage(l, c)
                }
                Toast.makeText(this, R.string.lang_set_done, Toast.LENGTH_SHORT).show()
            }
            .setNegativeButton(R.string.dialog_cancel, null)
            .show()
    }

    private fun showImeDialog() {
        val imm = getSystemService(android.content.Context.INPUT_METHOD_SERVICE) as InputMethodManager
        val imes = imm.enabledInputMethodList ?: emptyList<InputMethodInfo>()
        if (imes.isEmpty()) {
            Toast.makeText(this, R.string.ime_set, Toast.LENGTH_SHORT).show()
            return
        }
        val labels = imes.map { it.loadLabel(packageManager).toString() }.toTypedArray()
        AlertDialog.Builder(this)
            .setTitle(R.string.ime_set)
            .setItems(labels) { _, which ->
                val pkg = imes[which].packageName
                withSetting { api ->
                    api?.setInputMethod(pkg)
                }
                Toast.makeText(this, labels[which], Toast.LENGTH_SHORT).show()
            }
            .setNegativeButton(R.string.dialog_cancel, null)
            .show()
    }

    override fun onDestroy() {
        super.onDestroy()
        conn?.let { runCatching { unbindService(it) } }
    }
}
