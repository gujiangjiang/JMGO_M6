package com.gujiangjiang.jmgocontrol.settings.system

import android.content.ComponentName
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import com.google.android.material.dialog.MaterialAlertDialogBuilder
import com.gujiangjiang.jmgocontrol.R

class AppsActivity : BrowserActivity() {
    private val filters = listOf(R.string.manage_all, R.string.manage_system, R.string.manage_user)
    private var filter = 0
    private val boot by lazy { intent.getBooleanExtra("boot", false) }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        filter = state?.getInt("filter") ?: 0
        b.title.setText(if (boot) R.string.m6_boot else R.string.manage_apps)
        b.tools.setOnClickListener {
            if (boot) refresh() else MaterialAlertDialogBuilder(this).setTitle(R.string.manage_apps)
                .setSingleChoiceItems(filters.map { getString(it) }.toTypedArray(), filter) { dialog, i ->
                    dialog.dismiss(); filter = i; refresh(true)
                }.show()
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putInt("filter", filter)
        super.onSaveInstanceState(outState)
    }

    override fun onResume() { super.onResume(); refresh() }

    private fun system(info: ApplicationInfo) = info.flags and (ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP) != 0

    private fun refresh(reset: Boolean = false) {
        val mode = filter
        b.tools.setText(if (boot) R.string.manage_refresh else filters[mode])
        load(reset) {
            val pm = packageManager
            val entries = if (boot) {
                pm.queryBroadcastReceivers(Intent(Intent.ACTION_BOOT_COMPLETED), PackageManager.GET_DISABLED_COMPONENTS)
                    .map { it.activityInfo }.filter { !system(it.applicationInfo) && it.packageName != packageName }
                    .map { receiver ->
                        val component = ComponentName(receiver.packageName, receiver.name)
                        val enabled = when (pm.getComponentEnabledSetting(component)) {
                            PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> receiver.enabled
                            PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
                            else -> false
                        }
                        Entry(R.drawable.ic_sync, receiver.applicationInfo.loadLabel(pm).toString(), component.flattenToShortString(),
                            getString(if (enabled) R.string.on else R.string.off)) {
                            confirm(if (enabled) R.string.off_action else R.string.on_action,
                                component.flattenToShortString() + "\n" + getString(R.string.m6_boot_note)) {
                                change(receiver.packageName, component, !enabled)
                            }
                        }
                    }
            } else pm.getInstalledApplications(PackageManager.GET_DISABLED_COMPONENTS)
                .filter { mode == 0 || system(it) == (mode == 1) }
                .map { info ->
                    val name = info.loadLabel(pm).toString()
                    Entry(if (system(info)) R.drawable.ic_settings else R.drawable.ic_toolbox, name, info.packageName,
                        getString(if (!info.enabled) R.string.manage_disabled else if (system(info)) filters[1] else filters[2])) {
                        actions(info, name)
                    }
                }
            entries.sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.label })
        }
    }

    private fun details(pkg: String) {
        runCatching { startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$pkg"))) }
            .onFailure { openSettings(Settings.ACTION_MANAGE_APPLICATIONS_SETTINGS) }
    }

    private fun actions(info: ApplicationInfo, name: String) {
        val pkg = info.packageName
        val choices = linkedMapOf<Int, () -> Unit>()
        val launch = packageManager.getLeanbackLaunchIntentForPackage(pkg) ?: packageManager.getLaunchIntentForPackage(pkg)
        if (info.enabled && launch != null) choices[R.string.manage_open] = { runCatching { startActivity(launch) }.onFailure { failed() }; Unit }
        choices[R.string.manage_details] = { details(pkg) }
        if (pkg != packageName) {
            val toggle = if (info.enabled) R.string.adb_disable else R.string.adb_enable
            choices[toggle] = {
                if (system(info)) details(pkg) else confirm(toggle, "$name\n$pkg") { change(pkg, null, !info.enabled) }
            }
            if (!system(info)) choices[R.string.adb_uninstall] = {
                confirm(R.string.adb_uninstall, "$name\n$pkg") {
                    runCatching { startActivity(Intent(Intent.ACTION_UNINSTALL_PACKAGE, Uri.parse("package:$pkg"))) }
                        .onFailure { details(pkg) }
                }
            }
        }
        menu(name, choices)
    }

    private fun change(pkg: String, receiver: ComponentName?, enable: Boolean) {
        val pm = packageManager
        runCatching {
            if (receiver == null) pm.setApplicationEnabledSetting(pkg, if (enable) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                else PackageManager.COMPONENT_ENABLED_STATE_DISABLED_USER, 0)
            else pm.setComponentEnabledSetting(receiver, if (enable) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                else PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
        }.onSuccess { refresh() }.onFailure {
            failed()
            if (receiver == null) details(pkg)
        }
    }
}
