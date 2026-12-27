package io.github.quentinemusee.zeni.widget

import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMethodCodec
import java.nio.ByteBuffer

/** Plays the part of Dart at the other end of the channels. */
class Dart(
    /** Whether it answers what it is asked. */
    private val answers: () -> Boolean = { true },
    /** Hears the methods it is asked. */
    private val hear: (String) -> Unit = {},
) : BinaryMessenger {
    private val handlers = mutableMapOf<String, BinaryMessenger.BinaryMessageHandler>()

    /** What the event channels said. */
    val events = mutableListOf<Any?>()

    /** Has Kotlin run [method], and returns its answer. */
    fun call(channel: String, method: String, arguments: Any? = null): Any? {
        val message = CODEC.encodeMethodCall(MethodCall(method, arguments))
        var answer: ByteBuffer? = null
        handlers.getValue(channel).onMessage(message.flip() as ByteBuffer) { answer = it }
        return answer?.let { CODEC.decodeEnvelope(it.flip() as ByteBuffer) }
    }

    override fun send(channel: String, message: ByteBuffer?) = send(channel, message, null)

    override fun send(
        channel: String,
        message: ByteBuffer?,
        callback: BinaryMessenger.BinaryReply?,
    ) {
        message!!.flip()
        if (callback == null) {
            events += CODEC.decodeEnvelope(message)
        } else {
            hear(CODEC.decodeMethodCall(message).method)
            val answer = CODEC.encodeSuccessEnvelope(null).flip() as ByteBuffer
            if (answers()) callback.reply(answer)
        }
    }

    override fun setMessageHandler(
        channel: String,
        handler: BinaryMessenger.BinaryMessageHandler?,
    ) {
        if (handler == null) handlers -= channel else handlers[channel] = handler
    }

    private companion object {
        val CODEC: StandardMethodCodec = StandardMethodCodec.INSTANCE
    }
}
