package com.gujiangjiang.jmgocontrol.push

import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Bundle
import androidx.core.content.FileProvider
import com.gujiangjiang.jmgocontrol.R
import com.gujiangjiang.jmgocontrol.core.BaseActivity
import com.gujiangjiang.jmgocontrol.databinding.ActivityManagerDetailBinding
import java.io.File
import java.net.Inet4Address

class PushActivity : BaseActivity() {
    private lateinit var b: ActivityManagerDetailBinding
    private var session: PushServer? = null
    private var worker: Thread? = null
    private var pending: File? = null

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        b = ActivityManagerDetailBinding.inflate(layoutInflater)
        setContentView(b.root)
        b.heading.setText(R.string.push_title)
        b.description.setText(R.string.push_help)
        b.action.setText(R.string.push_restart)
        b.action.setOnClickListener {
            b.description.setText(R.string.push_help)
            startSession()
        }
        pending = state?.getString("pending")?.let { File(it) }
    }

    override fun onResume() {
        super.onResume()
        if (pending == null) startSession()
    }

    override fun onPause() {
        stopSession()
        super.onPause()
    }

    private fun stopSession() {
        session?.close()
        session = null
        worker?.interrupt()
        worker = null
        b.detail.text = "—"
    }

    private fun startSession() {
        stopSession()
        b.status.setText(R.string.push_wait)
        val directory = File(cacheDir, "incoming")
        lateinit var server: PushServer
        fun update(id: Int, value: String) = runOnUiThread {
            if (session === server) {
                when (id) {
                    R.string.push_address -> b.detail.text = getString(id, value.substringBefore('\n'), value.substringAfter('\n'))
                    R.string.push_locked, R.string.push_offline -> {
                        b.detail.text = "—"
                        b.status.setText(id)
                    }
                    else -> b.status.text = getString(id, value)
                }
            }
        }
        val page = assets.open("push.html").bufferedReader().use { it.readText() }
            .replace("@labels@", org.json.JSONArray(listOf(R.string.app_name, R.string.push_title,
                R.string.push_web, R.string.push_send, R.string.push_verify, R.string.push_install,
                R.string.push_invalid, R.string.push_locked, R.string.push_space, R.string.push_code_error,
                R.string.push_disconnected, R.string.push_code, R.string.push_choose,
                R.string.push_replace).map { getString(it) }).toString())
        server = PushServer(directory, page, ::update, { file ->
            @Suppress("DEPRECATION")
            val info = packageManager.getPackageArchiveInfo(file.path, PackageManager.GET_SIGNATURES)
            @Suppress("DEPRECATION")
            info != null && !info.signatures.isNullOrEmpty()
        }, { file ->
            runOnUiThread {
                if (session === server) openInstaller(file) else file.delete()
            }
        })
        session = server
        worker = Thread {
            try {
                directory.listFiles()?.filter { it.lastModified() < System.currentTimeMillis() - 86400000L }
                    ?.forEach { it.delete() }
                val cm = getSystemService(ConnectivityManager::class.java)!!
                val network = cm.activeNetwork ?: error("Offline")
                val caps = cm.getNetworkCapabilities(network) ?: error("Offline")
                require(caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET))
                val address = cm.getLinkProperties(network)?.linkAddresses?.map { it.address }
                    ?.filterIsInstance<Inet4Address>()?.firstOrNull { it.isSiteLocalAddress } ?: error("No LAN")
                server.serve(address)
            } catch (_: Exception) {
                update(R.string.push_offline, "")
            } finally {
                server.close()
            }
        }.also { it.start() }
    }

    private fun openInstaller(file: File) {
        stopSession()
        pending = file
        try {
            val uri = FileProvider.getUriForFile(this, "$packageName.push", file)
            b.status.setText(R.string.push_install)
            startActivityForResult(Intent(Intent.ACTION_INSTALL_PACKAGE, uri).apply {
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                putExtra(Intent.EXTRA_RETURN_RESULT, true)
            }, 1)
        } catch (_: Exception) {
            file.delete()
            pending = null
            b.status.setText(R.string.push_failed)
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putString("pending", pending?.path)
        super.onSaveInstanceState(outState)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 1) {
            pending?.delete()
            pending = null
            b.description.setText(if (resultCode == RESULT_OK) R.string.push_done else R.string.push_failed)
        }
    }
}
