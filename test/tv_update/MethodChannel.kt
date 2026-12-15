package io.flutter.plugin.common

interface MethodChannel {
    interface Result {
        fun success(value: Any?)
        fun error(code: String, message: String?, details: Any?)
    }
}
