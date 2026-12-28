package com.junwan666.openclawzh

/**
 * Classifies OpenClaw stderr lines so normal logger output is not shown as
 * `[ERR]` in the app log screen.
 *
 * OpenClaw writes its structured logs to stderr; only actual errors should
 * keep the `[ERR]` prefix.
 */
object GatewayLogClassifier {
    private val pinoLevelRegex = Regex(
        "\"level\"\\s*:\\s*\"?(\\d+|trace|debug|info|warn|warning|error|fatal)\"?",
        RegexOption.IGNORE_CASE,
    )

    fun stderrLevelPrefix(message: String): String {
        val trimmed = message.trim()
        if (trimmed.isEmpty()) return "[ERR]"

        val level = pinoLevelRegex.find(trimmed)?.groupValues?.get(1)?.lowercase()
        if (level != null) {
            return when (level) {
                "10", "20", "30", "trace", "debug", "info" -> "[INFO]"
                "40", "warn", "warning" -> "[WARN]"
                else -> "[ERR]"
            }
        }

        if (trimmed.startsWith("[gateway] startup phase:") ||
            trimmed.startsWith("[gateway] startup trace:")
        ) {
            return "[INFO]"
        }

        return "[ERR]"
    }
}
