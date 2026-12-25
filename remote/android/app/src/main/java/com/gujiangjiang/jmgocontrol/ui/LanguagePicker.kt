package com.gujiangjiang.jmgocontrol.ui

import com.google.android.material.dialog.MaterialAlertDialogBuilder
import androidx.appcompat.app.AppCompatActivity
import com.gujiangjiang.jmgocontrol.App
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.AppPrefs

internal fun languageLabel(language: String) = when (language) {
    AppPrefs.LANG_ZH -> R.string.lang_zh
    AppPrefs.LANG_EN -> R.string.lang_en
    else -> R.string.lang_system
}

internal fun AppCompatActivity.chooseLanguage(prefs: AppPrefs) {
    val languages = listOf(AppPrefs.LANG_SYSTEM, AppPrefs.LANG_ZH, AppPrefs.LANG_EN)
    val labels = languages.map { getString(languageLabel(it)) }.toTypedArray()
    MaterialAlertDialogBuilder(this)
        .setTitle(R.string.as_lang)
        .setSingleChoiceItems(labels, languages.indexOf(prefs.lang)) { dialog, index ->
            dialog.dismiss()
            if (prefs.lang != languages[index]) {
                prefs.lang = languages[index]
                App.applyLang(prefs.lang)
                recreate()
            }
        }
        .setNegativeButton(R.string.dialog_cancel, null)
        .show()
}
