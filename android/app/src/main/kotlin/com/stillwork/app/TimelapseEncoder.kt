package com.stillwork.app

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ImageDecoder
import android.graphics.Paint
import android.graphics.RectF
import android.media.ExifInterface
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.opengl.EGL14
import android.opengl.EGLExt
import android.opengl.GLES20.*
import android.opengl.GLUtils
import android.view.Surface
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.max

internal object TimelapseEncoder {
    private const val WIDTH = 480
    private const val HEIGHT = 640
    private const val FPS = 25
    private const val FRAME_US = 1_000_000L / FPS

    fun normalize(input: File, output: File, mirror: Boolean) {
        val source = ImageDecoder.decodeBitmap(ImageDecoder.createSource(input)) { decoder, info, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            val longest = max(info.size.width, info.size.height)
            if (longest > 1600) {
                decoder.setTargetSize(info.size.width * 1600 / longest, info.size.height * 1600 / longest)
            }
        }
        val frame = Bitmap.createBitmap(WIDTH, HEIGHT, Bitmap.Config.ARGB_8888)
        try {
            val scale = max(WIDTH.toFloat() / source.width, HEIGHT.toFloat() / source.height)
            val left = (WIDTH - source.width * scale) / 2
            val top = (HEIGHT - source.height * scale) / 2
            val canvas = Canvas(frame)
            if (mirror) {
                val exif = ExifInterface(input.path).getAttributeInt(
                    ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL
                )
                // ImageDecoder already applies mirrored EXIF orientations.
                if (exif !in listOf(2, 4, 5, 7)) canvas.scale(-1f, 1f, WIDTH / 2f, HEIGHT / 2f)
            }
            canvas.drawBitmap(source, null, RectF(left, top, WIDTH - left, HEIGHT - top),
                Paint(Paint.FILTER_BITMAP_FLAG))
            output.outputStream().use { check(frame.compress(Bitmap.CompressFormat.JPEG, 84, it)) }
        } finally {
            frame.recycle()
            source.recycle()
        }
    }

    fun encode(paths: List<String>, output: File) {
        require(paths.isNotEmpty())
        val frameCount = max(2, paths.size)
        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, WIDTH, HEIGHT)
        format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
        format.setInteger(MediaFormat.KEY_PROFILE, MediaCodecInfo.CodecProfileLevel.AVCProfileBaseline)
        format.setInteger(MediaFormat.KEY_BIT_RATE, 2_000_000)
        format.setInteger(MediaFormat.KEY_FRAME_RATE, FPS)
        format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)

        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        var muxer: MediaMuxer? = null
        var surface: Surface? = null
        try {
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            val input = codec.createInputSurface()
            surface = input
            val container = MediaMuxer(output.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            muxer = container
            codec.start()
            val buffer = MediaCodec.BufferInfo()
            var track = -1
            var samples = 0

            fun drain(waitForEnd: Boolean) {
                val deadline = System.nanoTime() + 10_000_000_000L
                while (true) {
                    when (val index = codec.dequeueOutputBuffer(buffer, if (waitForEnd) 10_000 else 0)) {
                        MediaCodec.INFO_TRY_AGAIN_LATER -> {
                            if (!waitForEnd) return
                            check(System.nanoTime() < deadline) { "Encoder stopped delivering frames." }
                        }
                        MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                            check(track == -1)
                            track = container.addTrack(codec.outputFormat)
                            container.start()
                        }
                        else -> if (index >= 0) {
                            val eos = buffer.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                            try {
                                if (buffer.size > 0 && buffer.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                                    val sample = checkNotNull(codec.getOutputBuffer(index))
                                    sample.position(buffer.offset)
                                    sample.limit(buffer.offset + buffer.size)
                                    if (eos) buffer.flags = buffer.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM.inv()
                                    container.writeSampleData(track, sample, buffer)
                                    samples++
                                }
                            } finally {
                                codec.releaseOutputBuffer(index, false)
                            }
                            if (eos) return
                        }
                    }
                }
            }

            EncoderSurface(input).use { renderer ->
                repeat(frameCount) { index ->
                    drain(false)
                    val bitmap = checkNotNull(BitmapFactory.decodeFile(paths[minOf(index, paths.lastIndex)]))
                    try {
                        renderer.draw(bitmap, index * FRAME_US * 1000)
                    } finally {
                        bitmap.recycle()
                    }
                }
                codec.signalEndOfInputStream()
                drain(true)
            }
            check(samples == frameCount) { "Encoder returned $samples of $frameCount frames." }
            buffer.set(0, 0, frameCount * FRAME_US, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            container.writeSampleData(track, ByteBuffer.allocate(0), buffer)
            container.stop()
        } finally {
            try {
                muxer?.release()
            } finally {
                try {
                    codec.release()
                } finally {
                    surface?.release()
                }
            }
        }
    }

    private class EncoderSurface(surface: Surface) : AutoCloseable {
        private val display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        private var context = EGL14.EGL_NO_CONTEXT
        private var window = EGL14.EGL_NO_SURFACE
        private var program = 0
        private var texture = 0
        private val quad = ByteBuffer.allocateDirect(16 * Float.SIZE_BYTES)
            .order(ByteOrder.nativeOrder()).asFloatBuffer().apply {
                put(floatArrayOf(-1f, -1f, 0f, 1f, 1f, -1f, 1f, 1f,
                    -1f, 1f, 0f, 0f, 1f, 1f, 1f, 0f))
            }

        init {
            try {
                check(display != EGL14.EGL_NO_DISPLAY && EGL14.eglInitialize(display, null, 0, null, 0))
                val configs = arrayOfNulls<android.opengl.EGLConfig>(1)
                val count = IntArray(1)
                check(EGL14.eglChooseConfig(display, intArrayOf(
                    EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8,
                    EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                    EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT,
                    0x3142, 1, // EGL_RECORDABLE_ANDROID
                    EGL14.EGL_NONE
                ), 0, configs, 0, 1, count, 0) && count[0] > 0)
                val config = checkNotNull(configs[0])
                context = EGL14.eglCreateContext(display, config, EGL14.EGL_NO_CONTEXT,
                    intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE), 0)
                window = EGL14.eglCreateWindowSurface(display, config, surface,
                    intArrayOf(EGL14.EGL_NONE), 0)
                check(EGL14.eglMakeCurrent(display, window, window, context))
                program = glCreateProgram()
                val vertex = compile(GL_VERTEX_SHADER,
                    "attribute vec2 pos; attribute vec2 uv; varying vec2 tex; " +
                        "void main(){ gl_Position=vec4(pos,0.0,1.0); tex=uv; }")
                val fragment = compile(GL_FRAGMENT_SHADER,
                    "precision mediump float; varying vec2 tex; uniform sampler2D image; " +
                        "void main(){ gl_FragColor=texture2D(image,tex); }")
                glAttachShader(program, vertex)
                glAttachShader(program, fragment)
                glLinkProgram(program)
                glDeleteShader(vertex)
                glDeleteShader(fragment)
                val status = IntArray(1)
                glGetProgramiv(program, GL_LINK_STATUS, status, 0)
                check(status[0] == GL_TRUE) { glGetProgramInfoLog(program) }
                glUseProgram(program)
                val pos = glGetAttribLocation(program, "pos")
                val uv = glGetAttribLocation(program, "uv")
                glEnableVertexAttribArray(pos)
                glEnableVertexAttribArray(uv)
                glVertexAttribPointer(pos, 2, GL_FLOAT, false, 16, quad.position(0))
                glVertexAttribPointer(uv, 2, GL_FLOAT, false, 16, quad.position(2))
                val textures = IntArray(1)
                glGenTextures(1, textures, 0)
                texture = textures[0]
                glBindTexture(GL_TEXTURE_2D, texture)
                glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR)
                glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR)
                glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE)
                glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE)
                glViewport(0, 0, WIDTH, HEIGHT)
            } catch (error: Exception) {
                close()
                throw error
            }
        }

        fun draw(bitmap: Bitmap, timestampNs: Long) {
            GLUtils.texImage2D(GL_TEXTURE_2D, 0, bitmap, 0)
            glDrawArrays(GL_TRIANGLE_STRIP, 0, 4)
            check(glGetError() == GL_NO_ERROR) { "Could not draw frame." }
            check(EGLExt.eglPresentationTimeANDROID(display, window, timestampNs))
            check(EGL14.eglSwapBuffers(display, window))
        }

        private fun compile(type: Int, source: String): Int {
            val shader = glCreateShader(type)
            glShaderSource(shader, source)
            glCompileShader(shader)
            val status = IntArray(1)
            glGetShaderiv(shader, GL_COMPILE_STATUS, status, 0)
            check(status[0] == GL_TRUE) { glGetShaderInfoLog(shader) }
            return shader
        }

        override fun close() {
            if (display == EGL14.EGL_NO_DISPLAY) return
            if (EGL14.eglGetCurrentContext() == context && context != EGL14.EGL_NO_CONTEXT) {
                glDeleteTextures(1, intArrayOf(texture), 0)
                glDeleteProgram(program)
            }
            EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
            if (window != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display, window)
            if (context != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(display, context)
            EGL14.eglTerminate(display)
            EGL14.eglReleaseThread()
        }
    }
}
