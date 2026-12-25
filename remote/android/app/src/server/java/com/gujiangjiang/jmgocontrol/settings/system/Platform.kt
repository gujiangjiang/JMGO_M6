package com.gujiangjiang.jmgocontrol.settings.system

import android.content.Context
import android.content.Intent
import android.provider.Settings
import android.widget.Toast
import com.gujiangjiang.jmgocontrol.R

internal fun Context.hasSettingService(): Boolean = runCatching {
    val intent = Intent("com.jmgo.systemapi.SettingService").setPackage("com.jmgo.systemapi")
    packageManager.resolveService(intent, 0)?.serviceInfo?.exported == true
}.getOrDefault(false)

internal fun Context.openSettings(action: String) {
    if (runCatching { startActivity(Intent(action)) }.isSuccess) return
    if (runCatching { startActivity(Intent(Settings.ACTION_SETTINGS)) }.isFailure) failed()
}

internal fun Context.failed() = Toast.makeText(this, R.string.m6_failed, Toast.LENGTH_LONG).show()
