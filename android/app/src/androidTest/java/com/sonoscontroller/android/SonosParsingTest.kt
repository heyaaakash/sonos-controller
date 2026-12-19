package com.sonoscontroller.android

import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.net.InetAddress
import java.net.ServerSocket
import java.util.concurrent.atomic.AtomicReference
import kotlin.concurrent.thread

@RunWith(AndroidJUnit4::class)
class SonosParsingTest {
    @Test
    fun topologyKeepsCoordinatorAndExcludesInvisibleDevices() {
        val topology = """<ZoneGroupState><ZoneGroups><ZoneGroup Coordinator="RINCON_A">
            <ZoneGroupMember UUID="RINCON_A" ZoneName="Bedroom" Location="http://192.168.1.10:1400/xml/device_description.xml" />
            <ZoneGroupMember UUID="RINCON_B" ZoneName="Kitchen" Location="http://192.168.1.11:1400/xml/device_description.xml" />
            <ZoneGroupMember UUID="RINCON_C" ZoneName="Satellite" Invisible="1" Location="http://192.168.1.12:1400/xml/device_description.xml" />
        </ZoneGroup></ZoneGroups></ZoneGroupState>"""
        val rooms = SonosTopology.parseTopology(topology)
        assertEquals(listOf("Bedroom", "Kitchen"), rooms.map { it.name })
        assertEquals(listOf("RINCON_A", "RINCON_A"), rooms.map { it.coordinator })
    }

    @Test
    fun favoritesKeepUrisAndEmbeddedMetadata() {
        val xml = """<DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" xmlns:r="urn:schemas-rinconnetworks-com:metadata-1-0/upnp/">
            <item id="FV:2/1" parentID="FV:2"><dc:title>Favorite</dc:title><upnp:class>object.item.audioItem</upnp:class><res>x-sonosapi-stream:test</res><r:resMD>&lt;DIDL-Lite&gt;&lt;item/&gt;&lt;/DIDL-Lite&gt;</r:resMD></item>
            <container id="FV:2/2" parentID="FV:2"><dc:title>Folder</dc:title></container>
        </DIDL-Lite>"""
        val items = SonosLibrary.parseItems(xml)
        assertEquals(2, items.size)
        assertEquals("Favorite", items[0].title)
        assertEquals("x-sonosapi-stream:test", items[0].uri)
        assertTrue(items[0].metadata.contains("<DIDL-Lite>"))
        assertFalse(items[0].container)
        assertTrue(items[1].container)
    }

    @Test
    fun responseParserReadsEscapedSonosXml() {
        val response = """<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><Result>&lt;DIDL-Lite/&gt;</Result></s:Body></s:Envelope>"""
        val fields = readXmlFields(response.byteInputStream(), setOf("Result"))
        assertEquals("<DIDL-Lite/>", fields["Result"])
    }
    @Test
    fun browseRequestsFavoritesAndParsesSpeakerResponse() {
        val request = AtomicReference("")
        ServerSocket(1400, 1, InetAddress.getByName("127.0.0.1")).use { server ->
            server.soTimeout = 5000
            val worker = thread {
                server.accept().use { socket ->
                    socket.soTimeout = 5000
                    val reader = socket.getInputStream().bufferedReader()
                    val headers = StringBuilder()
                    while (true) {
                        val line = reader.readLine() ?: break
                        if (line.isEmpty()) break
                        headers.appendLine(line)
                    }
                    request.set(headers.toString())
                    val didl = """<DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/"><item id="1" parentID="FV:2"><dc:title>Station</dc:title><res>x-sonosapi-stream:station</res></item></DIDL-Lite>"""
                    val escaped = didl.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
                    val response = """<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><Result>$escaped</Result><NumberReturned>1</NumberReturned><TotalMatches>1</TotalMatches></s:Body></s:Envelope>""".toByteArray()
                    val output = socket.getOutputStream()
                    output.write("HTTP/1.1 200 OK\r\nContent-Type: text/xml\r\nContent-Length: ${response.size}\r\nConnection: close\r\n\r\n".toByteArray())
                    output.write(response)
                    output.flush()
                }
            }
            val items = SonosLibrary.browse("127.0.0.1", "FV:2")
            worker.join(5000)
            assertEquals("Station", items.single().title)
            assertTrue(request.get().startsWith("POST /MediaServer/ContentDirectory/Control"))
            assertTrue(request.get().contains("ContentDirectory:1#Browse"))
        }
    }

}
