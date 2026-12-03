// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import CoreAudio
import Foundation

/// 无状态 HAL 读取与地址工具；调用方在各自的串行生命周期队列中使用，不将原生对象送到主线程。
enum AudioHAL {
  static func resourceWasRemoved(_ status: OSStatus) -> Bool {
    status == noErr || status == kAudioHardwareBadDeviceError
      || status == kAudioHardwareBadObjectError
  }
  static let system = AudioObjectID(kAudioObjectSystemObject)

  static func address(
    _ selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
    element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
  ) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
  }

  static func uint(
    _ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
    element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
  ) -> UInt32? {
    var property = address(selector, scope: scope, element: element)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    guard AudioObjectGetPropertyData(object, &property, 0, nil, &size, &value) == noErr,
      size == MemoryLayout<UInt32>.size
    else { return nil }
    return value
  }

  static func scalar(_ object: AudioObjectID, _ property: AudioObjectPropertyAddress) -> Float32? {
    var property = property
    var value: Float32 = 0
    var size = UInt32(MemoryLayout<Float32>.size)
    guard AudioObjectGetPropertyData(object, &property, 0, nil, &size, &value) == noErr,
      size == MemoryLayout<Float32>.size, value.isFinite
    else { return nil }
    return value
  }

  static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var property = address(selector)
    var value: CFString?
    var size = UInt32(MemoryLayout<CFString?>.size)
    let status = withUnsafeMutablePointer(to: &value) {
      AudioObjectGetPropertyData(object, &property, 0, nil, &size, $0)
    }
    return status == noErr ? value as String? : nil
  }

  static func ids(
    _ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
  ) -> [AudioObjectID]? {
    var property = address(selector, scope: scope)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(object, &property, 0, nil, &size) == noErr,
      size <= 65_536, size % 4 == 0
    else { return nil }
    guard size > 0 else { return [] }
    var values = [AudioObjectID](repeating: 0, count: Int(size) / 4)
    let capacity = size
    let status = values.withUnsafeMutableBytes {
      AudioObjectGetPropertyData(object, &property, 0, nil, &size, $0.baseAddress!)
    }
    guard status == noErr, size <= capacity, size % 4 == 0 else { return nil }
    return Array(values.prefix(Int(size) / 4))
  }

  /// StreamConfiguration 是 IOProc 的真实缓冲区布局；不能用声道数猜测 buffer 索引。
  static func bufferChannels(_ object: AudioObjectID, direction: AudioDirection) -> [UInt32]? {
    var property = address(
      kAudioDevicePropertyStreamConfiguration,
      scope: direction == .input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput)
    var size: UInt32 = 0
    let headerSize = MemoryLayout<AudioBufferList>.size - MemoryLayout<AudioBuffer>.size
    guard AudioObjectGetPropertyDataSize(object, &property, 0, nil, &size) == noErr,
      size >= headerSize, size <= 65_536
    else { return nil }
    let memory = UnsafeMutableRawPointer.allocate(
      byteCount: max(Int(size), MemoryLayout<AudioBufferList>.size),
      alignment: MemoryLayout<AudioBufferList>.alignment)
    defer { memory.deallocate() }
    let capacity = size
    guard AudioObjectGetPropertyData(object, &property, 0, nil, &size, memory) == noErr,
      size <= capacity
    else { return nil }
    let list = memory.assumingMemoryBound(to: AudioBufferList.self)
    guard list.pointee.mNumberBuffers <= 1024,
      headerSize + Int(list.pointee.mNumberBuffers) * MemoryLayout<AudioBuffer>.size <= Int(size)
    else { return nil }
    return UnsafeMutableAudioBufferListPointer(list).map(\.mNumberChannels)
  }

  static func settable(_ object: AudioObjectID, _ property: AudioObjectPropertyAddress) -> Bool {
    var property = property
    var value = DarwinBoolean(false)
    return AudioObjectIsPropertySettable(object, &property, &value) == noErr && value.boolValue
  }

  static func elements(
    _ object: AudioObjectID, direction: AudioDirection, selector: AudioObjectPropertySelector
  ) -> [AudioObjectPropertyAddress] {
    let scope =
      direction == .output ? kAudioDevicePropertyScopeOutput : kAudioDevicePropertyScopeInput
    let main = address(selector, scope: scope)
    var query = main
    if AudioObjectHasProperty(object, &query) { return [main] }
    // 仅回退到设备明确提供的声道，不假定所有硬件都具有两个音量控制。
    return (1...32).compactMap { channel in
      let candidate = address(selector, scope: scope, element: UInt32(channel))
      var query = candidate
      return AudioObjectHasProperty(object, &query) ? candidate : nil
    }
  }

  static func writableElements(
    _ object: AudioObjectID, direction: AudioDirection, selector: AudioObjectPropertySelector
  ) -> [AudioObjectPropertyAddress] {
    let scope =
      direction == .output ? kAudioDevicePropertyScopeOutput : kAudioDevicePropertyScopeInput
    let main = address(selector, scope: scope)
    if settable(object, main) { return [main] }
    // 某些设备的主音量只读，实际可写控制在各声道上。
    return (1...32).compactMap { channel in
      let candidate = address(selector, scope: scope, element: UInt32(channel))
      return settable(object, candidate) ? candidate : nil
    }
  }

  static func volume(_ object: AudioObjectID, direction: AudioDirection) -> Double? {
    let values = elements(object, direction: direction, selector: kAudioDevicePropertyVolumeScalar)
      .compactMap { scalar(object, $0) }
    guard !values.isEmpty else { return nil }
    return min(1, max(0, Double(values.reduce(0, +)) / Double(values.count)))
  }

  static func muted(_ object: AudioObjectID, direction: AudioDirection) -> Bool? {
    let properties = elements(object, direction: direction, selector: kAudioDevicePropertyMute)
    let values = properties.compactMap {
      uint(object, $0.mSelector, scope: $0.mScope, element: $0.mElement)
    }
    return values.isEmpty ? nil : values.allSatisfy { $0 != 0 }
  }

  static func defaultDevice(_ direction: AudioDirection) -> AudioObjectID? {
    uint(
      system,
      direction == .output
        ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice
    )
    .flatMap { $0 == kAudioObjectUnknown ? nil : $0 }
  }

  static func devices() -> [AudioDeviceInfo] {
    let playing = playingOutputDevices()
    return (ids(system, kAudioHardwarePropertyDevices) ?? []).compactMap { id in
      guard uint(id, kAudioDevicePropertyDeviceIsAlive) == 1,
        uint(id, kAudioDevicePropertyIsHidden) != 1,
        let uid = string(id, kAudioDevicePropertyDeviceUID), !uid.hasPrefix("XStats.Audio.")
      else { return nil }
      let input =
        !(ids(id, kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeInput) ?? []).isEmpty
      let outputStreams =
        ids(id, kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeOutput) ?? []
      let output = !outputStreams.isEmpty
      guard input || output else { return nil }
      let transport = uint(id, kAudioDevicePropertyTransportType)
      let bluetooth =
        transport == kAudioDeviceTransportTypeBluetooth
        || transport == kAudioDeviceTransportTypeBluetoothLE
      return AudioDeviceInfo(
        id: id, uid: uid, name: string(id, kAudioObjectPropertyName) ?? uid,
        hasInput: input, hasOutput: output, inputVolume: volume(id, direction: .input),
        outputVolume: volume(id, direction: .output),
        inputMuted: muted(id, direction: .input), outputMuted: muted(id, direction: .output),
        canSetInputVolume: !writableElements(
          id, direction: .input, selector: kAudioDevicePropertyVolumeScalar
        ).isEmpty,
        canSetOutputVolume: !writableElements(
          id, direction: .output, selector: kAudioDevicePropertyVolumeScalar
        ).isEmpty,
        canSetInputMute: !writableElements(
          id, direction: .input, selector: kAudioDevicePropertyMute
        ).isEmpty,
        canSetOutputMute: !writableElements(
          id, direction: .output, selector: kAudioDevicePropertyMute
        ).isEmpty,
        bluetoothAddress: bluetooth ? BluetoothAudioDevice.address(in: uid) : nil,
        canBeDefaultInput: input
          && uint(
            id, kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: kAudioDevicePropertyScopeInput)
            == 1,
        canBeDefaultOutput: output
          && uint(
            id, kAudioDevicePropertyDeviceCanBeDefaultDevice, scope: kAudioDevicePropertyScopeOutput
          ) == 1,
        outputKind: outputKind(
          transport: transport,
          dataSource: output
            ? uint(id, kAudioDevicePropertyDataSource, scope: kAudioDevicePropertyScopeOutput)
            : nil,
          terminalTypes: outputStreams.compactMap { uint($0, kAudioStreamPropertyTerminalType) },
          bluetoothHeadphones: bluetooth
            && BluetoothAudioClient.isHeadphone(address: BluetoothAudioDevice.address(in: uid))),
        isRunningOutput: output ? playing.map { $0.contains(id) } : nil,
        isBuiltIn: transport == kAudioDeviceTransportTypeBuiltIn)
    }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  /// 端点信息优先于连接方式；未知蓝牙设备保留通用无线类别，不按名称猜测型号。
  static func outputKind(
    transport: UInt32?, dataSource: UInt32?, terminalTypes: [UInt32],
    bluetoothHeadphones: Bool = false
  )
    -> AudioOutputKind
  {
    if dataSource == 0x6864_706E { return .headphones }  // 内置插孔的 'hdpn'
    if dataSource == 0x6973_706B { return .speaker }  // 内置扬声器的 'ispk'
    if terminalTypes.contains(kAudioStreamTerminalTypeHeadphones) { return .headphones }
    if bluetoothHeadphones { return .headphones }
    if terminalTypes.contains(kAudioStreamTerminalTypeSpeaker) { return .speaker }
    switch transport {
    case kAudioDeviceTransportTypeBuiltIn: return .speaker
    case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return .bluetooth
    case kAudioDeviceTransportTypeUSB: return .usb
    case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return .display
    default: return .unknown
    }
  }

  /// 不只比较设备 UID：采样率或流布局变更后旧回调格式必须失效。
  static func streamSignature(_ outputUID: String) -> [UInt64]? {
    guard
      let output = (ids(system, kAudioHardwarePropertyDevices) ?? [])
        .first(where: { string($0, kAudioDevicePropertyDeviceUID) == outputUID }),
      uint(output, kAudioDevicePropertyDeviceIsAlive) == 1
    else { return nil }
    let preferred =
      ids(
        output, kAudioDevicePropertyPreferredChannelsForStereo,
        scope: kAudioDevicePropertyScopeOutput) ?? []
    var result: [UInt64] = [UInt64(preferred.count)] + preferred.map(UInt64.init)
    // 双工设备的输入流也会改变 tap 的缓冲区偏移，必须一并使管线失效。
    for scope in [kAudioDevicePropertyScopeInput, kAudioDevicePropertyScopeOutput] {
      let streams: [UInt32]
      if let found = ids(output, kAudioDevicePropertyStreams, scope: scope) {
        streams = found
      } else if scope == kAudioDevicePropertyScopeInput {
        streams = []
      } else {
        return nil
      }
      result.append(UInt64(scope))
      for stream in streams {
        guard let format = streamFormat(stream) else { return nil }
        result += [
          UInt64(stream), UInt64(uint(stream, kAudioStreamPropertyIsActive) ?? 0),
          UInt64(uint(stream, kAudioStreamPropertyStartingChannel) ?? 0),
          format.mSampleRate.bitPattern,
          UInt64(format.mFormatID), UInt64(format.mFormatFlags), UInt64(format.mBytesPerFrame),
          UInt64(format.mChannelsPerFrame), UInt64(format.mBitsPerChannel),
        ]
      }
    }
    return result
  }

  static func streamFormat(
    _ stream: AudioObjectID,
    selector: AudioObjectPropertySelector = kAudioStreamPropertyVirtualFormat
  ) -> AudioStreamBasicDescription? {
    var property = address(selector)
    var format = AudioStreamBasicDescription()
    var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    return AudioObjectGetPropertyData(stream, &property, 0, nil, &size, &format) == noErr
      ? format : nil
  }

  /// 设备全局 running 标记也会被纯录音触发；输出播放必须同时匹配进程的输出状态和输出路由。
  /// 不加载应用名称、包和图标；14.0–14.3 无法确认时保持未知。
  static func playingOutputDevices() -> Set<AudioObjectID>? {
    guard #available(macOS 14.4, *), let output = defaultDevice(.output),
      let transport = uint(output, kAudioDevicePropertyTransportType),
      transport == kAudioDeviceTransportTypeBluetooth
        || transport == kAudioDeviceTransportTypeBluetoothLE,
      let processes = ids(system, kAudioHardwarePropertyProcessObjectList)
    else { return nil }
    return outputPlaybackDevices(
      processes,
      running: {
        uint($0, kAudioProcessPropertyIsRunningOutput)
      },
      outputs: {
        ids($0, kAudioProcessPropertyDevices, scope: kAudioDevicePropertyScopeOutput)
      })
  }

  /// 输入录音和其他设备上的播放不能点亮当前输出；读取失败保持未知，不能当作停止。
  static func outputPlaybackDevices(
    _ processes: [AudioObjectID], running: (AudioObjectID) -> UInt32?,
    outputs: (AudioObjectID) -> [AudioObjectID]?
  ) -> Set<AudioObjectID>? {
    var playing = Set<AudioObjectID>()
    for process in processes {
      guard let active = running(process) else { return nil }
      guard active == 1 else { continue }
      guard let devices = outputs(process) else { return nil }
      playing.formUnion(devices)
    }
    return playing
  }

  static func applicationSnapshot() -> (applications: [AudioApplication], activity: [UInt32]) {
    guard #available(macOS 14.4, *) else { return ([], []) }
    var groups: [String: (name: String, url: URL?, ids: [AudioObjectID], playing: Bool)] = [:]
    var activity: [UInt32] = []
    for object in (ids(system, kAudioHardwarePropertyProcessObjectList) ?? []).sorted() {
      let pid = uint(object, kAudioProcessPropertyPID) ?? 0
      guard pid != UInt32(ProcessInfo.processInfo.processIdentifier) else { continue }
      let output = uint(object, kAudioProcessPropertyIsRunningOutput) ?? UInt32.max
      activity += [object, pid, output]
      guard pid != 0, let app = NSRunningApplication(processIdentifier: pid_t(pid)) else {
        continue
      }
      var url = app.bundleURL
      // 浏览器等辅助进程归到最外层应用包，避免给同一应用显示多个滑杆。
      if let child = url {
        var ancestor = child.deletingLastPathComponent()
        for _ in 0..<24 {
          if ancestor.pathExtension == "app" { url = ancestor }
          let parent = ancestor.deletingLastPathComponent()
          if parent == ancestor { break }
          ancestor = parent
        }
      }
      let bundle = url.flatMap(Bundle.init(url:))
      let identifier = bundle?.bundleIdentifier ?? app.bundleIdentifier ?? "pid:\(pid):\(object)"
      let name =
        (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
        ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String) ?? app.localizedName
        ?? identifier
      let playing = output == 1
      if var existing = groups[identifier] {
        existing.ids.append(object)
        existing.playing = existing.playing || playing
        groups[identifier] = existing
      } else {
        groups[identifier] = (name, url, [object], playing)
      }
    }
    let applications = groups.map {
      AudioApplication(
        id: $0.key, name: $0.value.name, bundleURL: $0.value.url,
        processObjectIDs: $0.value.ids.sorted(), isPlaying: $0.value.playing)
    }
    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    return (applications, activity)
  }

  /// 只读连接身份与播放标记，不加载应用包或枚举音频设备，供通知遗漏时做轻量校验。
  static func applicationActivity() -> [UInt32] {
    guard #available(macOS 14.4, *) else { return [] }
    return (ids(system, kAudioHardwarePropertyProcessObjectList) ?? []).sorted().flatMap { object in
      let pid = uint(object, kAudioProcessPropertyPID) ?? 0
      guard pid != UInt32(ProcessInfo.processInfo.processIdentifier) else { return [UInt32]() }
      return [object, pid, uint(object, kAudioProcessPropertyIsRunningOutput) ?? UInt32.max]
    }
  }
}
