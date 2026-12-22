package com.gujiangjiang.jmgocontrol.remote.session

import com.gujiangjiang.jmgocontrol.core.AppPrefs
import com.gujiangjiang.jmgocontrol.remote.agent.AgentClient

/**
 * 远程设备会话上下文。
 *
 * 「远程工具箱 / 远程文件管理」此前各复制了一份相同的样板：从 Intent extra 读
 * ip/name、回退到 AppPrefs.lastRemoteIp/Name、空 name 时用 ip 兜底，以及
 * `client(): AgentClient = AgentClient(ip, DEFAULT_PORT, prefs.agentClientPin)` 工厂。
 * 这里收拢为一个小数据持有类。
 */
class RemoteSession(
    val ip: String,
    val name: String
) {
    val displayName: String get() = if (name.isEmpty()) ip else name

    fun client(pin: String): AgentClient = AgentClient(ip, AgentClient.DEFAULT_PORT, pin)

    companion object {
        fun fromExtras(
            ipExtra: String?,
            nameExtra: String?,
            prefs: AppPrefs
        ): RemoteSession {
            val ip = ipExtra ?: prefs.lastRemoteIp
            val name = nameExtra ?: prefs.lastRemoteName
            return RemoteSession(ip, name)
        }
    }
}
