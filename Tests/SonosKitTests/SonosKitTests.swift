import Foundation
import AVFoundation
import Testing
@testable import SonosKit

struct SonosKitTests {
    @Test
    func soapEnvelopeEscapingAndFormatting() {
        let envelope = XMLHelpers.buildSOAPEnvelope(
            serviceType: SonosServiceDescriptor.avTransport.serviceType,
            action: "SetAVTransportURI",
            arguments: [
                ("InstanceID", "0"),
                ("CurrentURI", "http://192.168.1.50:14080/stream.wav?a=1&b=2"),
                ("CurrentURIMetaData", "<DIDL-Lite><dc:title>Mac & Sonos</dc:title></DIDL-Lite>")
            ]
        )

        #expect(envelope.contains("xmlns:u=\"urn:schemas-upnp-org:service:AVTransport:1\""))
        #expect(envelope.contains("<CurrentURI>http://192.168.1.50:14080/stream.wav?a=1&amp;b=2</CurrentURI>"))
        #expect(envelope.contains("&lt;DIDL-Lite&gt;&lt;dc:title&gt;Mac &amp; Sonos&lt;/dc:title&gt;&lt;/DIDL-Lite&gt;"))
    }

    @Test
    func zoneGroupTopologyParsing() {
        let xml = """
        <ZoneGroupState>
          <ZoneGroups>
            <ZoneGroup Coordinator="RINCON_1111" ID="RINCON_1111:1">
              <ZoneGroupMember UUID="RINCON_1111" Location="http://192.168.1.20:1400/xml/device_description.xml" ZoneName="Living Room" SoftwareVersion="81.1-58074" SWGen="2" HTSatChanMapSet="RINCON_1111:LF,RF;RINCON_2222:SW"/>
              <ZoneGroupMember UUID="RINCON_2222" Location="http://192.168.1.21:1400/xml/device_description.xml" ZoneName="Living Room" Invisible="1" SWGen="2"/>
              <ZoneGroupMember UUID="RINCON_3333" Location="http://192.168.1.22:1400/xml/device_description.xml" ZoneName="Kitchen" SWGen="2"/>
            </ZoneGroup>
          </ZoneGroups>
        </ZoneGroupState>
        """
        let groups = XMLHelpers.parseZoneGroupState(xml)
        #expect(groups.count == 1)
        #expect(groups[0].coordinatorUUID == "RINCON_1111")
        #expect(groups[0].members.count == 3)
        #expect(groups[0].visibleMembers.count == 2)
        #expect(groups[0].displayName == "Living Room + 1")

        let coord = groups[0].coordinator
        #expect(coord?.ip == "192.168.1.20")
        #expect(coord?.hasSubBonded == true)
        #expect(coord?.isSoundbar == true)
    }

    @Test
    func didlLiteAndStreamMetadataParsing() {
        let didl = XMLHelpers.buildStreamDIDL(
            title: "Mac System Audio",
            artist: "MacBook Pro",
            album: "Local Wi-Fi Stream",
            streamURL: "http://192.168.1.50:14080/stream.wav",
            artURL: "http://192.168.1.50:14080/artwork.png"
        )
        let track = XMLHelpers.parseTrackMetadata(from: didl)
        #expect(track.title == "Mac System Audio")
        #expect(track.artist == "MacBook Pro")
        #expect(track.album == "Local Wi-Fi Stream")
        #expect(track.uri == "http://192.168.1.50:14080/stream.wav")
        #expect(track.albumArtURI == "http://192.168.1.50:14080/artwork.png")
    }

    @Test
    func alarmListParsing() {
        let xml = """
        <Alarms>
          <Alarm ID="42" StartTime="07:30:00" Duration="01:00:00" Recurrence="WEEKDAYS" Enabled="1" RoomUUID="RINCON_1111" ProgramURI="x-rincon-buzzer:0" PlayMode="SHUFFLE" Volume="35" IncludeLinkedZones="1"/>
        </Alarms>
        """
        let alarms = XMLHelpers.parseAlarms(xml)
        #expect(alarms.count == 1)
        #expect(alarms[0].id == "42")
        #expect(alarms[0].startLocalTime == "07:30:00")
        #expect(alarms[0].recurrence == "WEEKDAYS")
        #expect(alarms[0].enabled == true)
        #expect(alarms[0].playMode == .shuffle)
        #expect(alarms[0].volume == 35)
        #expect(alarms[0].includeLinkedZones == true)
    }

    @Test
    func wavHeaderAndPCMEncoding() throws {
        let header16 = WAVStreamBuilder.makeStreamingHeader(sampleRate: 48_000, channels: 2, bitsPerSample: 16)
        #expect(header16.count == 44)
        #expect(String(data: header16[0..<4], encoding: .ascii) == "RIFF")
        #expect(String(data: header16[8..<12], encoding: .ascii) == "WAVE")
        #expect(String(data: header16[12..<16], encoding: .ascii) == "fmt ")
        #expect(String(data: header16[36..<40], encoding: .ascii) == "data")

        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: true))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4))
        buffer.frameLength = 4
        if let ptr = buffer.floatChannelData?[0] {
            ptr[0] = 1.0
            ptr[1] = -1.0
            ptr[2] = 0.0
            ptr[3] = 0.5
        }
        let encoded16 = WAVStreamBuilder.encodePCM(from: buffer, bitDepth: .bit16)
        #expect(encoded16.data.count == 16)
        #expect(encoded16.rmsLevel > 0.2)

        let encoded24 = WAVStreamBuilder.encodePCM(from: buffer, bitDepth: .bit24)
        #expect(encoded24.data.count == 24)
    }

    @Test
    func playModeConversionRoundTrip() {
        for shuffle in [false, true] {
            for repeatMode in RepeatMode.allCases {
                let mode = PlayMode.from(shuffle: shuffle, repeatMode: repeatMode)
                #expect(mode.isShuffled == shuffle)
                #expect(mode.repeatMode == repeatMode)
            }
        }
    }

    @Test
    func timeFormatting() {
        #expect(XMLHelpers.parseTimeStringToSeconds("01:02:03") == 3723)
        #expect(XMLHelpers.formatSecondsToTimeString(3723) == "01:02:03")
    }

    @Test
    func balanceChannelMappingRoundTrip() {
        #expect(SonosServiceClient.channelsFromBalance(0) == (100, 100))
        #expect(SonosServiceClient.channelsFromBalance(-40) == (100, 60))
        #expect(SonosServiceClient.channelsFromBalance(35) == (65, 100))
        #expect(SonosServiceClient.balanceFromChannels(left: 100, right: 60) == -40)
        #expect(SonosServiceClient.balanceFromChannels(left: 65, right: 100) == 35)
        #expect(SonosServiceClient.balanceFromChannels(left: 100, right: 100) == 0)
    }

    @Test
    func localFileMimeTypes() {
        #expect(LocalAudioHTTPServer.mimeType(forExtension: "flac") == "audio/flac")
        #expect(LocalAudioHTTPServer.mimeType(forExtension: "MP3") == "audio/mpeg")
        #expect(LocalAudioHTTPServer.mimeType(forExtension: "wav") == "audio/wav")
        #expect(LocalAudioHTTPServer.mimeType(forExtension: "m4a") == "audio/mp4")
    }

    @Test
    func sceneAndRadioStationCodableRoundTrip() throws {
        let scene = SonosScene(
            name: "Movie Night",
            icon: "film",
            coordinatorUUID: "RINCON_1111",
            memberUUIDs: ["RINCON_1111", "RINCON_2222"],
            speakerVolumes: ["RINCON_1111": 35, "RINCON_2222": 20],
            nightMode: true,
            dialogLevel: true
        )
        let encodedScene = try JSONEncoder().encode(scene)
        let decodedScene = try JSONDecoder().decode(SonosScene.self, from: encodedScene)
        #expect(decodedScene == scene)

        let station = CustomRadioStation(name: "FIP", url: "https://icecast.radiofrance.fr/fip-hifi.aac")
        let encodedStation = try JSONEncoder().encode(station)
        let decodedStation = try JSONDecoder().decode(CustomRadioStation.self, from: encodedStation)
        #expect(decodedStation == station)
    }

    @Test
    func didlStreamContentAndYouTubeHelpers() {
        let radioDIDL = """
        <DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" xmlns:r="urn:schemas-rinconnetworks-com:metadata-1-0/" xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/">
          <item id="-1" parentID="-1" restricted="true">
            <dc:title>BBC Radio 6</dc:title>
            <r:streamContent>Radiohead - Everything In Its Right Place</r:streamContent>
            <upnp:albumArtURI>/getaa?s=1&amp;u=radio</upnp:albumArtURI>
          </item>
        </DIDL-Lite>
        """
        let meta = XMLHelpers.parseTrackMetadata(from: radioDIDL)
        #expect(meta.artist == "Radiohead")
        #expect(meta.title == "Everything In Its Right Place")
        #expect(meta.albumArtURI == "/getaa?s=1&u=radio")

        #expect(MacMediaMetadataFetcher.extractYouTubeVideoID(from: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=12s") == "dQw4w9WgXcQ")
        #expect(MacMediaMetadataFetcher.extractYouTubeVideoID(from: "https://music.youtube.com/watch?v=abc123XYZ") == "abc123XYZ")
        #expect(MacMediaMetadataFetcher.extractYouTubeVideoID(from: "https://youtu.be/xyz987") == "xyz987")
        #expect(MacMediaMetadataFetcher.cleanYouTubeTitle("(3) Daft Punk - Giorgio by Moroder - YouTube") == "Daft Punk - Giorgio by Moroder")
        #expect(MacMediaMetadataFetcher.cleanYouTubeTitle("Meena Bazaar | YouTube Music") == "Meena Bazaar")
        #expect(MacMediaMetadataFetcher.mediaURLScore(url: "https://music.youtube.com/watch?v=4S903k-BJYU", isFrontWindow: false) >
                MacMediaMetadataFetcher.mediaURLScore(url: "https://www.youtube.com/watch?v=JBHKqmh-XKk", isFrontWindow: false))
    }
}
