package com.gujiangjiang.jmgocontrol.ui

import com.google.android.material.dialog.MaterialAlertDialogBuilder
import android.text.InputType
import android.widget.EditText
import android.widget.FrameLayout
import androidx.appcompat.app.AlertDialog
import androidx.appcompat.app.AppCompatActivity
import com.gujiangjiang.jmgocontrol.R

/**
 * 通用对话框构造。
 *
 * 之前「带输入框的 AlertDialog」（外层 FrameLayout 内衬 EditText，带统一内边距）在
 * 遥控面板、应用设置、远程工具箱、Wi-Fi 设置等处被重复手写。这里收拢为一个助手。
 */
object Dialogs {

    /**
     * 构建一个单行文本输入对话框（未 show，返回 builder 供调用方定制）。
     * @param title 对话框标题（String 资源）
     * @param initial 初始文本
     * @param hint 输入框 hint
     * @param numberOnly true 时输入法限制为数字键盘
     * @param onOk 点确定时回调（参数为输入文本）
     */
    fun input(
        activity: AppCompatActivity,
        title: Int,
        initial: String? = null,
        hint: String? = null,
        numberOnly: Boolean = false,
        onOk: (String) -> Unit
    ): AlertDialog.Builder {
        val dp = activity.resources.displayMetrics.density
        val pad = (16 * dp).toInt()
        val wrap = FrameLayout(activity).apply {
            setPadding(pad, pad / 2, pad, 0)
        }
        val et = EditText(activity).apply {
            if (hint != null) this.hint = hint
            if (numberOnly) inputType = InputType.TYPE_CLASS_NUMBER
            if (!initial.isNullOrEmpty()) {
                setText(initial)
                setSelection(text.length)
            }
        }
        wrap.addView(et)
        return MaterialAlertDialogBuilder(activity)
            .setTitle(title)
            .setView(wrap)
            .setPositiveButton(R.string.dialog_ok) { _, _ -> onOk(et.text.toString()) }
            .setNegativeButton(R.string.dialog_cancel, null)
    }

    /** 弹出一个带标题/消息/唯一确定按钮的确认框。 */
    fun confirm(
        activity: AppCompatActivity,
        title: String,
        message: Int,
        positive: Int = R.string.dialog_ok,
        action: () -> Unit
    ) {
        MaterialAlertDialogBuilder(activity)
            .setTitle(title)
            .setMessage(message)
            .setPositiveButton(positive) { _, _ -> action() }
            .setNegativeButton(R.string.dialog_cancel, null)
            .show()
    }
}
