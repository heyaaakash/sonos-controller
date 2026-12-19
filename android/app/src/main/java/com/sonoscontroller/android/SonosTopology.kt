package com.sonoscontroller.android

import android.util.Xml
import java.net.HttpURLConnection
import java.net.Inet4Address
import java.net.InetAddress
import java.net.URL
import org.xmlpull.v1.XmlPullParser

data class SonosRoom(val id: String, val name: String, val address: String, val coordinator: String)

internal object SonosTopology {
    fun rooms(address: String): List<SonosRoom> {
        val service = "urn:schemas-upnp-org:service:ZoneGroupTopology:1"
        val body = """<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:GetZoneGroupState xmlns:u="$service"/></s:Body></s:Envelope>"""
        val connection = URL("http://$address:1400/ZoneGroupTopology/Control").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = 3000
            connection.readTimeout = 3000
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "text/xml; charset=utf-8")
            connection.setRequestProperty("SOAPACTION", "\"$service#GetZoneGroupState\"")
            connection.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            check(connection.responseCode in 200..299) { "Could not load rooms (${connection.responseCode})." }
            val topology = connection.inputStream.use { readXmlFields(it, setOf("ZoneGroupState"))["ZoneGroupState"] }
                ?: error("Speaker did not return its rooms.")
            return parseTopology(topology)
        } finally {
            connection.disconnect()
        }
    }

    internal fun parseTopology(topology: String): List<SonosRoom> {
        val parser = Xml.newPullParser()
        parser.setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL, false)
        parser.setInput(topology.byteInputStream(), null)
        val result = mutableListOf<SonosRoom>()
        var coordinator = ""
        var event = parser.eventType
        while (event != XmlPullParser.END_DOCUMENT) {
            if (event == XmlPullParser.DOCDECL) error("Unsupported room data.")
            if (event == XmlPullParser.START_TAG && parser.name == "ZoneGroup") {
                coordinator = parser.getAttributeValue(null, "Coordinator").orEmpty()
            }
            if (event == XmlPullParser.START_TAG && parser.name == "ZoneGroupMember" && parser.getAttributeValue(null, "Invisible") != "1") {
                val id = parser.getAttributeValue(null, "UUID").orEmpty()
                val name = parser.getAttributeValue(null, "ZoneName").orEmpty()
                val host = runCatching { URL(parser.getAttributeValue(null, "Location")).host }.getOrNull().orEmpty()
                val ip = runCatching { if (host.matches(Regex("[0-9.]+"))) InetAddress.getByName(host) else null }.getOrNull()
                if (id.isNotBlank() && coordinator.isNotBlank() && ip is Inet4Address && (ip.isSiteLocalAddress || ip.isLinkLocalAddress)) {
                    result.add(SonosRoom(id, name.ifBlank { "Sonos speaker" }, ip.hostAddress.orEmpty(), coordinator))
                }
            }
            event = parser.nextToken()
        }
        return result.distinctBy { it.id }.sortedBy { it.name.lowercase() }
    }

    fun coordinatorAddress(address: String): String {
        val rooms = rooms(address)
        val selected = rooms.firstOrNull { it.address == address } ?: return address
        return rooms.firstOrNull { it.id == selected.coordinator }?.address ?: address
    }
}
