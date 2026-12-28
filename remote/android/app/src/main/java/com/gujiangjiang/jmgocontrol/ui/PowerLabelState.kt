package com.gujiangjiang.jmgocontrol.ui

import android.content.Context
import com.gujiangjiang.jmgocontrol.R

/** 桌面标识的偏好与可用性，独立于厂商的供电读数。 */
internal enum class PowerLabelState(val note: Int, val selected: Boolean? = null) {
    OFF(R.string.m6_label_note, false), ON(R.string.m6_label_note, true),
    PATCH_REQUIRED(R.string.m6_label_patch), STORAGE(R.string.m6_label_storage),
    READING(R.string.tb_working), UNKNOWN(R.string.m6_failed)
}

internal fun RowBuilder.powerLabel(context: Context, state: PowerLabelState, busy: Boolean, change: (Boolean) -> Unit) {
    val selected = state.selected
    val value = when (selected) {
        true -> context.getString(R.string.on)
        false -> context.getString(R.string.off)
        null -> if (state == PowerLabelState.READING) "…" else "—"
    }
    addRow(R.drawable.ic_power, context.getString(R.string.m6_label), context.getString(state.note), value,
        enabled = !busy && selected != null, onClick = { if (selected != null) change(!selected) })
}
