package com.gujiangjiang.jmgocontrol.threading

import androidx.appcompat.app.AppCompatActivity

/**
 * 通用 UI 线程投递工具。
 *
 * 后台线程（网络 / IO / 反射读写）结束后把结果投回主线程时，都会用
 * `runOnUiThread { if (!isFinishing) ... }` 守卫——Activity 已结束就不该再碰视图。
 * 这里收拢成一个顶层函数，避免各处重复 `isFinishing` 判断（此前在多个 Activity 里各写一份）。
 *
 * 用法（注意：线程 lambda 里 `this` 即 Activity）：
 * ```
 * Thread { onUi(this) { ... } }.start()
 * ```
 */
fun onUi(activity: AppCompatActivity, block: () -> Unit) {
    activity.runOnUiThread {
        if (!activity.isFinishing && !activity.isDestroyed) block()
    }
}

/** 不带生命周期守卫的普通主线程投递。 */
fun postUi(activity: AppCompatActivity, block: () -> Unit) {
    activity.runOnUiThread(block)
}
