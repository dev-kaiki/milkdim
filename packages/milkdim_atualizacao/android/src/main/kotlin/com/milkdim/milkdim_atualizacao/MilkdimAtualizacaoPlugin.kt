package com.milkdim.milkdim_atualizacao

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Provider próprio, para não disputar o nome com o de outros pacotes. */
class AtualizacaoFileProvider : FileProvider()

/**
 * Entrega o APK baixado ao instalador do Android. Quem confirma é a pessoa, na
 * tela do sistema, e o Android recusa um APK assinado com outra chave.
 */
class MilkdimAtualizacaoPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var canal: MethodChannel
    private lateinit var contexto: Context

    override fun onAttachedToEngine(b: FlutterPlugin.FlutterPluginBinding) {
        contexto = b.applicationContext
        canal = MethodChannel(b.binaryMessenger, "milkdim_atualizacao")
        canal.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(b: FlutterPlugin.FlutterPluginBinding) {
        canal.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "podeInstalar" -> result.success(podeInstalar())
                "pedirPermissao" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        contexto.startActivity(
                            Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:${contexto.packageName}"),
                            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                    }
                    result.success(null)
                }
                "instalar" -> {
                    val apk = File(call.argument<String>("caminho")!!)
                    val uri = FileProvider.getUriForFile(
                        contexto, "${contexto.packageName}.milkdim_atualizacao", apk
                    )
                    contexto.startActivity(
                        Intent(Intent.ACTION_VIEW)
                            .setDataAndType(uri, "application/vnd.android.package-archive")
                            .addFlags(
                                Intent.FLAG_ACTIVITY_NEW_TASK or
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION
                            )
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("atualizacao", e.message, null)
        }
    }

    private fun podeInstalar(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            contexto.packageManager.canRequestPackageInstalls()
}
