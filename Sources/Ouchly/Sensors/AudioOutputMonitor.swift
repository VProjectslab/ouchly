import Foundation
import CoreAudio

/// Watches the default audio output device. When it's headphones (Bluetooth,
/// USB, or anything headphone-named), Ouchly can stay silent so a slap during
/// a call doesn't yowl into the meeting.
final class AudioOutputMonitor: ObservableObject {

    @Published private(set) var deviceName = "?"
    @Published private(set) var isHeadphones = false

    private var listenerBlock: AudioObjectPropertyListenerBlock?
    private var defaultOutputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    // Wired 3.5mm headphones do NOT change the default device — the same
    // built-in device switches its data source to 'hdpn'. So we also watch
    // the data source of whatever device is current.
    private var dataSourceDevice = AudioDeviceID(0)
    private var dataSourceBlock: AudioObjectPropertyListenerBlock?
    private var dataSourceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyDataSource,
        mScope: kAudioObjectPropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    func start() {
        refresh()
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        listenerBlock = block
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &defaultOutputAddress, DispatchQueue.main, block)
    }

    func stop() {
        if let block = listenerBlock {
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &defaultOutputAddress, DispatchQueue.main, block)
        }
        listenerBlock = nil
        detachDataSourceListener()
    }

    private func attachDataSourceListener(to deviceID: AudioDeviceID) {
        guard deviceID != dataSourceDevice else { return }
        detachDataSourceListener()
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        dataSourceBlock = block
        dataSourceDevice = deviceID
        AudioObjectAddPropertyListenerBlock(deviceID, &dataSourceAddress,
                                            DispatchQueue.main, block)
    }

    private func detachDataSourceListener() {
        if let block = dataSourceBlock, dataSourceDevice != 0 {
            AudioObjectRemovePropertyListenerBlock(dataSourceDevice, &dataSourceAddress,
                                                   DispatchQueue.main, block)
        }
        dataSourceBlock = nil
        dataSourceDevice = 0
    }

    private func refresh() {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = defaultOutputAddress
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address, 0, nil, &size, &deviceID) == noErr, deviceID != 0 else {
            deviceName = "?"
            isHeadphones = false
            return
        }

        // Transport type: Bluetooth/USB output = external, treat as headphones.
        var transport = UInt32(0)
        var tSize = UInt32(MemoryLayout<UInt32>.size)
        var tAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(deviceID, &tAddress, 0, nil, &tSize, &transport)

        // Device name for the wired-jack case ("External Headphones").
        var nameRef: Unmanaged<CFString>?
        var nSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var nAddress = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(deviceID, &nAddress, 0, nil, &nSize, &nameRef)
        let name = (nameRef?.takeRetainedValue() as String?) ?? "?"

        // Wired jack: the built-in device's data source becomes 'hdpn'.
        attachDataSourceListener(to: deviceID)
        var dataSource = UInt32(0)
        var dsSize = UInt32(MemoryLayout<UInt32>.size)
        var dsAddress = dataSourceAddress
        let dsResult = AudioObjectGetPropertyData(deviceID, &dsAddress, 0, nil, &dsSize, &dataSource)
        let wiredHeadphones = dsResult == noErr && dataSource == 0x6864_706E  // 'hdpn'

        let externalTransport = [
            kAudioDeviceTransportTypeBluetooth,
            kAudioDeviceTransportTypeBluetoothLE,
            kAudioDeviceTransportTypeUSB,
        ].contains(transport)
        let headphoneName = ["headphone", "airpods", "buds", "kopfhörer", "écouteur", "наушник"]
            .contains { name.lowercased().contains($0) }

        deviceName = wiredHeadphones ? "\(name) → jack" : name
        isHeadphones = externalTransport || headphoneName || wiredHeadphones
    }
}
