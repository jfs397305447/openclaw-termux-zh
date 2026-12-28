package com.junwan666.openclawzh

import org.junit.Assert.assertEquals
import org.junit.Test

class GatewayLogClassifierTest {
    @Test
    fun `gateway startup phase lines are informational`() {
        assertEquals(
            "[INFO]",
            GatewayLogClassifier.stderrLevelPrefix(
                "[gateway] startup phase: entry.run-main-import 103.5ms total=734.7ms",
            ),
        )
        assertEquals(
            "[INFO]",
            GatewayLogClassifier.stderrLevelPrefix(
                "[gateway] startup trace: boot 10.0ms total=20.0ms",
            ),
        )
    }

    @Test
    fun `pino level fields map to info warn and error prefixes`() {
        assertEquals(
            "[INFO]",
            GatewayLogClassifier.stderrLevelPrefix(
                "{\"level\":30,\"msg\":\"gateway ready\"}",
            ),
        )
        assertEquals(
            "[WARN]",
            GatewayLogClassifier.stderrLevelPrefix(
                "{\"level\":40,\"msg\":\"slow startup\"}",
            ),
        )
        assertEquals(
            "[ERR]",
            GatewayLogClassifier.stderrLevelPrefix(
                "{\"level\":50,\"msg\":\"bind failed\"}",
            ),
        )
        assertEquals(
            "[ERR]",
            GatewayLogClassifier.stderrLevelPrefix(
                "{\"level\":\"error\",\"msg\":\"boom\"}",
            ),
        )
    }

    @Test
    fun `plain error lines stay errors`() {
        assertEquals(
            "[ERR]",
            GatewayLogClassifier.stderrLevelPrefix("Error: listen EADDRINUSE :::18789"),
        )
        assertEquals("[ERR]", GatewayLogClassifier.stderrLevelPrefix(""))
    }
}
