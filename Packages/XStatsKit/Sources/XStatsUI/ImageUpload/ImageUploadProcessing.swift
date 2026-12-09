// SPDX-License-Identifier: AGPL-3.0-or-later

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import libwebp

enum ImageUploadOutputFormat: String, Codable, CaseIterable, Sendable {
  case original, webp, avif, jpeg, png

  var isAvailable: Bool {
    switch self {
    case .original, .webp: true
    case .avif, .jpeg, .png:
      type.map { ImageUploadProcessing.imageIODestinationTypes.contains($0.identifier) } ?? false
    }
  }

  var supportsQuality: Bool {
    switch self {
    case .webp, .avif, .jpeg: true
    case .original, .png: false
    }
  }

  fileprivate var type: UTType? {
    switch self {
    case .original: nil
    case .webp: .webP
    case .avif: UTType("public.avif")
    case .jpeg: .jpeg
    case .png: .png
    }
  }
}

struct ImageUploadProcessingOptions: Codable, Equatable, Sendable {
  var format: ImageUploadOutputFormat = .original
  var quality: Double = 0.8
  var removesCaptureMetadata = true
}

struct ImageUploadEncodedImage: Sendable {
  let data: Data
  let contentType: String
  let fileExtension: String
}

enum ImageUploadProcessing {
  enum Failure: Error, Equatable, Sendable {
    case invalidImage
    case sizeLimit
    case multipleFrames
    case formatUnavailable
    case encodingFailed
  }

  static let maxBytes = 20_000_000
  private static let maxPixels = 40_000_000
  fileprivate static let imageIODestinationTypes = Set(
    CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])

  static func thumbnail(for data: Data) -> Data? {
    let initialSize = 72
    let readOptions = [kCGImageSourceShouldCache: false] as CFDictionary
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: initialSize,
    ]
    guard !Task.isCancelled,
      let source = CGImageSourceCreateWithData(data as CFData, readOptions),
      let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { return nil }
    // 每档都从第一张小图缩放，避免重新解码整图或累积插值误差。
    for maxPixelSize in [initialSize, 48, 32] {
      guard !Task.isCancelled else { return nil }
      if let encoded = try? encodePixels(
        thumbnail, type: .png, quality: 1, stripsMetadata: true, maxPixelSize: maxPixelSize),
        encoded.data.count <= 10 * 1024
      {
        return encoded.data
      }
    }
    return nil
  }

  static func prepare(data: Data, options: ImageUploadProcessingOptions) throws
    -> ImageUploadEncodedImage
  {
    try Task.checkCancellation()
    guard data.count <= maxBytes else { throw Failure.sizeLimit }
    let readOptions = [kCGImageSourceShouldCache: false] as CFDictionary
    guard let source = CGImageSourceCreateWithData(data as CFData, readOptions),
      CGImageSourceGetStatus(source) == .statusComplete,
      let identifier = CGImageSourceGetType(source) as String?,
      let sourceType = UTType(identifier), sourceType.conforms(to: .image)
    else { throw Failure.invalidImage }

    let frameCount = CGImageSourceGetCount(source)
    guard frameCount > 0,
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, readOptions) as? [String: Any],
      let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
      let height = properties[kCGImagePropertyPixelHeight as String] as? Int
    else { throw Failure.invalidImage }
    try checkDimensions(width: width, height: height)

    var isAnimatedWebP = false
    var isLosslessWebP = false
    if sourceType == .webP {
      var features = WebPBitstreamFeatures()
      let status = data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
        WebPGetFeatures(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count, &features)
      }
      guard status == VP8_STATUS_OK else { throw Failure.invalidImage }
      try checkDimensions(width: Int(features.width), height: Int(features.height))
      isAnimatedWebP = features.has_animation != 0
      isLosslessWebP = features.format == 2  // VP8L
    }

    if options.format == .original && !options.removesCaptureMetadata {
      // 保留文件字节时逐帧校验尺寸，避免把单帧检查当作整个文件的校验。
      for index in 1..<frameCount {
        try Task.checkCancellation()
        guard
          let frame = CGImageSourceCopyPropertiesAtIndex(source, index, readOptions)
            as? [String: Any],
          let frameWidth = frame[kCGImagePropertyPixelWidth as String] as? Int,
          let frameHeight = frame[kCGImagePropertyPixelHeight as String] as? Int
        else { throw Failure.invalidImage }
        try checkDimensions(width: frameWidth, height: frameHeight)
      }
      return try result(data, type: sourceType)
    }
    guard frameCount == 1, !isAnimatedWebP,
      sourceType != .png || !hasPNGAnimationControl(data)
    else { throw Failure.multipleFrames }
    let type = try destinationType(for: options.format, original: sourceType)
    let lossySource =
      sourceType == .jpeg || sourceType == .heic || sourceType == .heif
      || (sourceType == .webP && !isLosslessWebP)
    // 保持原格式时仍需重编码像素。对有损源使用常见的高质量档，避免体积大幅增加。
    let quality = options.format == .original && lossySource ? 0.9 : normalizedQuality(options)
    let orientation = properties[kCGImagePropertyOrientation as String] as? Int ?? 1

    // 正向原图可直接继承文件属性和元数据，JPEG 需要先处理透明像素。
    if !options.removesCaptureMetadata, orientation == 1, type != .webP, type != .jpeg {
      let encoded = try encodeImageIO(type: type) { destination in
        CGImageDestinationAddImageFromSource(
          destination, source, 0, encodingProperties(quality: quality) as CFDictionary)
      }
      return try result(encoded, type: type)
    }

    let image: CGImage?
    if orientation == 1 {
      image = CGImageSourceCreateImageAtIndex(source, 0, readOptions)
    } else {
      // 强制从全尺寸像素生成，避免使用自带缩略图或继续依赖方向标签。
      image = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceShouldCache: false,
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: max(width, height),
        ] as CFDictionary)
    }
    guard let image else { throw Failure.invalidImage }
    try checkDimensions(width: image.width, height: image.height)
    try Task.checkCancellation()

    if options.removesCaptureMetadata {
      // 只传递像素，并在原生编码前换成标准色彩空间，隔离原始 ICC、预览图和私有字段。
      if type == .webP {
        return try result(
          encodeWebP(
            image, quality: quality, lossless: options.format == .original && isLosslessWebP),
          type: type)
      }
      return try encodePixels(image, type: type, quality: quality, stripsMetadata: true)
    }

    var photoProperties = properties.filter { photoMetadataKeys.contains($0.key) }
    if var tiff = photoProperties[kCGImagePropertyTIFFDictionary as String] as? [String: Any] {
      tiff.removeValue(forKey: kCGImagePropertyTIFFOrientation as String)
      photoProperties[kCGImagePropertyTIFFDictionary as String] = tiff
    }
    let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, readOptions).flatMap {
      CGImageMetadataCreateMutableCopy($0)
    }
    if let metadata {
      CGImageMetadataRemoveTagWithPath(metadata, nil, "tiff:Orientation" as CFString)
    }

    if type == .webP {
      let encoded = try encodeWebP(image, quality: quality, lossless: false)
      let exif = try webPExif(image: image, properties: photoProperties, metadata: metadata)
      let xmp = metadata.flatMap { CGImageMetadataCreateXMPData($0, nil) as Data? }
      return try result(attachWebPMetadata(encoded, exif: exif, xmp: xmp), type: type)
    }
    photoProperties.merge(encodingProperties(quality: quality)) { _, setting in setting }
    if let metadata {
      photoProperties[kCGImageDestinationMetadata as String] = metadata
      photoProperties[kCGImageDestinationMergeMetadata as String] = true
    }
    let pixels: CGImage
    if type == .jpeg {
      guard let raster = try sRGBRaster(image, opaque: true).makeImage()
      else { throw Failure.encodingFailed }
      pixels = raster
    } else {
      pixels = image
    }
    let encoded = try encodeImageIO(type: type) { destination in
      CGImageDestinationAddImage(destination, pixels, photoProperties as CFDictionary)
    }
    return try result(encoded, type: type)
  }

  static func prepare(image: CGImage, options: ImageUploadProcessingOptions) throws
    -> ImageUploadEncodedImage
  {
    try Task.checkCancellation()
    try checkDimensions(width: image.width, height: image.height)
    let type = try destinationType(for: options.format, original: .png)
    return try encodePixels(
      image, type: type, quality: normalizedQuality(options),
      stripsMetadata: options.removesCaptureMetadata)
  }

  private static let photoMetadataKeys = Set(
    [
      kCGImagePropertyTIFFDictionary, kCGImagePropertyExifDictionary,
      kCGImagePropertyExifAuxDictionary, kCGImagePropertyGPSDictionary,
      kCGImagePropertyIPTCDictionary, kCGImagePropertyPNGDictionary,
    ].map { $0 as String })

  private static func destinationType(for format: ImageUploadOutputFormat, original: UTType) throws
    -> UTType
  {
    guard let type = format == .original ? original : format.type,
      type == .webP || imageIODestinationTypes.contains(type.identifier)
    else { throw Failure.formatUnavailable }
    return type
  }

  private static func checkDimensions(width: Int, height: Int) throws {
    guard width > 0, height > 0 else { throw Failure.invalidImage }
    guard width <= maxPixels / height else { throw Failure.sizeLimit }
  }

  private static func hasPNGAnimationControl(_ data: Data) -> Bool {
    // APNG 的 acTL 位于首个 IDAT 之前。即便解码器只报告默认图像，也拒绝重编码。
    data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
      var offset = 8
      while bytes.count - offset >= 12 {
        let name = bytes.loadUnaligned(fromByteOffset: offset + 4, as: UInt32.self).bigEndian
        if name == 0x6163_544c { return true }  // acTL
        if name == 0x4944_4154 { return false }  // IDAT
        let length = Int(bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self).bigEndian)
        guard length <= bytes.count - offset - 12 else { return false }
        offset += length + 12
      }
      return false
    }
  }

  private static func result(_ data: Data, type: UTType) throws -> ImageUploadEncodedImage {
    try Task.checkCancellation()
    guard data.count <= maxBytes else { throw Failure.sizeLimit }
    guard !data.isEmpty, let contentType = type.preferredMIMEType,
      let fileExtension = type.preferredFilenameExtension
    else { throw Failure.invalidImage }
    return ImageUploadEncodedImage(
      data: data, contentType: contentType, fileExtension: fileExtension)
  }

  private static func normalizedQuality(_ options: ImageUploadProcessingOptions) -> Double {
    guard options.format.supportsQuality else { return 1 }
    return options.quality.isFinite ? min(max(options.quality, 0), 1) : 0.8
  }

  private static func encodingProperties(quality: Double) -> [String: Any] {
    [kCGImageDestinationLossyCompressionQuality as String: quality]
  }

  private static func encodePixels(
    _ image: CGImage, type: UTType, quality: Double, stripsMetadata: Bool, maxPixelSize: Int? = nil
  ) throws -> ImageUploadEncodedImage {
    if type == .webP {
      return try result(encodeWebP(image, quality: quality, lossless: false), type: type)
    }
    let pixels: CGImage
    var properties = encodingProperties(quality: quality)
    if stripsMetadata || type == .jpeg {
      guard
        let raster = try sRGBRaster(image, opaque: type == .jpeg, maxPixelSize: maxPixelSize)
          .makeImage()
      else { throw Failure.encodingFailed }
      pixels = raster
    } else {
      pixels = image
    }
    if stripsMetadata { properties[kCGImageDestinationEmbedThumbnail as String] = false }
    let encoded = try encodeImageIO(type: type) { destination in
      CGImageDestinationAddImage(destination, pixels, properties as CFDictionary)
    }
    return try result(encoded, type: type)
  }

  private static func encodeImageIO(
    type: UTType, addImage: (CGImageDestination) -> Void
  ) throws -> Data {
    let output = BoundedOutput()
    let info = Unmanaged.passUnretained(output).toOpaque()
    var callbacks = CGDataConsumerCallbacks(
      putBytes: { info, bytes, count in
        guard let info else { return 0 }
        return Unmanaged<BoundedOutput>.fromOpaque(info).takeUnretainedValue()
          .append(bytes, count: count) ? count : 0
      }, releaseConsumer: nil)
    guard let consumer = CGDataConsumer(info: info, cbks: &callbacks),
      let destination = CGImageDestinationCreateWithDataConsumer(
        consumer, type.identifier as CFString, 1, nil)
    else { throw Failure.formatUnavailable }
    addImage(destination)
    let succeeded = CGImageDestinationFinalize(destination)
    return try output.finish(succeeded: succeeded)
  }

  private static func sRGBRaster(
    _ image: CGImage, opaque: Bool = false, maxPixelSize: Int? = nil
  ) throws -> CGContext {
    let largestDimension = max(image.width, image.height)
    let scale = maxPixelSize.map { min(1, Double($0) / Double(largestDimension)) } ?? 1
    let width = max(1, Int((Double(image.width) * scale).rounded()))
    let height = max(1, Int((Double(image.height) * scale).rounded()))
    let alphaInfo: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
    let bitmapInfo =
      CGBitmapInfo.byteOrder32Big.rawValue
      | alphaInfo.rawValue
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: colorSpace, bitmapInfo: bitmapInfo)
    else { throw Failure.encodingFailed }
    let bounds = CGRect(x: 0, y: 0, width: width, height: height)
    if opaque {
      // JPEG 无法保存 alpha，先铺白色再合成半透明像素。
      context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
      context.fill(bounds)
      context.setBlendMode(.normal)
    } else {
      context.setBlendMode(.copy)
    }
    if scale < 1 { context.interpolationQuality = .high }
    context.draw(image, in: bounds)
    return context
  }

  private static func encodeWebP(_ image: CGImage, quality: Double, lossless: Bool) throws -> Data {
    let maxDimension = Int(WEBP_MAX_DIMENSION)
    guard image.width <= maxDimension, image.height <= maxDimension
    else { throw Failure.sizeLimit }
    var config = WebPConfig()
    var picture = WebPPicture()
    guard WebPConfigInit(&config) != 0, WebPPictureInit(&picture) != 0
    else { throw Failure.encodingFailed }
    defer { WebPPictureFree(&picture) }
    config.lossless = lossless ? 1 : 0
    config.quality = Float(quality * 100)
    picture.use_argb = lossless ? 1 : 0
    picture.width = Int32(image.width)
    picture.height = Int32(image.height)

    let raster = try sRGBRaster(image)
    guard let pixels = raster.data?.assumingMemoryBound(to: UInt8.self)
    else { throw Failure.encodingFailed }
    try withExtendedLifetime(raster) {
      // Core Graphics 的 RGBA 已乘 alpha，libwebp 接收未乘 alpha 的样本。
      for row in 0..<image.height {
        try Task.checkCancellation()
        for column in 0..<image.width {
          let pixel = pixels + row * raster.bytesPerRow + column * 4
          let alpha = Int(pixel[3])
          if alpha > 0 && alpha < 255 {
            for channel in 0..<3 {
              pixel[channel] = UInt8(clamping: (Int(pixel[channel]) * 255 + alpha / 2) / alpha)
            }
          }
        }
      }
      guard WebPPictureImportRGBA(&picture, pixels, Int32(raster.bytesPerRow)) != 0
      else { throw Failure.encodingFailed }
    }

    let output = BoundedOutput()
    picture.custom_ptr = Unmanaged.passUnretained(output).toOpaque()
    picture.writer = { bytes, count, picture in
      guard count != 0 else { return 1 }
      guard let bytes, let info = picture?.pointee.custom_ptr else { return 0 }
      return Unmanaged<BoundedOutput>.fromOpaque(info).takeUnretainedValue()
        .append(bytes, count: count) ? 1 : 0
    }
    picture.progress_hook = { _, _ in Task.isCancelled ? 0 : 1 }
    let succeeded = WebPEncode(&config, &picture) != 0
    return try output.finish(succeeded: succeeded)
  }

  private static func webPExif(
    image: CGImage, properties: [String: Any], metadata: CGImageMetadata?
  ) throws -> Data? {
    guard !properties.isEmpty || metadata != nil else { return nil }
    // 通过 ImageIO 序列化 EXIF，再取 JPEG 的 APP1 段。载体仅需要一个像素。
    guard let sample = image.cropping(to: CGRect(x: 0, y: 0, width: 1, height: 1))
    else { throw Failure.encodingFailed }
    var carrierProperties = properties
    carrierProperties.removeValue(forKey: kCGImagePropertyPNGDictionary as String)
    carrierProperties.removeValue(forKey: kCGImagePropertyIPTCDictionary as String)
    if let metadata {
      carrierProperties[kCGImageDestinationMetadata as String] = metadata
      carrierProperties[kCGImageDestinationMergeMetadata as String] = true
    }
    let carrier = try encodeImageIO(type: .jpeg) { destination in
      CGImageDestinationAddImage(destination, sample, carrierProperties as CFDictionary)
    }
    let exifHeader: [UInt8] = [0x45, 0x78, 0x69, 0x66, 0, 0]
    var marker = 2
    while marker + 4 <= carrier.count, carrier[marker] == 0xff {
      let kind = carrier[marker + 1]
      guard kind != 0xda, kind != 0xd9 else { break }
      let length = Int(carrier[marker + 2]) * 256 + Int(carrier[marker + 3])
      let payloadStart = marker + 4
      let segmentEnd = marker + 2 + length
      guard length >= 2, segmentEnd <= carrier.count else { break }
      let payload = carrier[payloadStart..<segmentEnd]
      if kind == 0xe1, payload.starts(with: exifHeader) {
        return Data(payload.dropFirst(exifHeader.count))
      }
      marker = segmentEnd
    }
    return nil
  }

  private static func attachWebPMetadata(_ image: Data, exif: Data?, xmp: Data?) throws -> Data {
    let chunks = [("EXIF", exif), ("XMP ", xmp)].compactMap { name, data in
      data.map { (name, $0) }
    }
    guard !chunks.isEmpty else { return image }
    // 在 Mux 分配结果前计入 VP8X 块及每个元数据块的头、填充字节。
    let hasExtendedHeader = image.dropFirst(12).prefix(4).elementsEqual("VP8X".utf8)
    let extendedHeaderSize = hasExtendedHeader ? 0 : 18
    let metadataSize = chunks.reduce(0) { $0 + $1.1.count + 8 + $1.1.count % 2 }
    guard metadataSize + extendedHeaderSize <= maxBytes - image.count
    else { throw Failure.sizeLimit }
    return try image.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
      var input = WebPData(bytes: bytes.bindMemory(to: UInt8.self).baseAddress, size: bytes.count)
      guard let mux = WebPMuxCreate(&input, 0) else { throw Failure.encodingFailed }
      defer { WebPMuxDelete(mux) }
      for (name, data) in chunks {
        let status = data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
          var chunk = WebPData(
            bytes: bytes.bindMemory(to: UInt8.self).baseAddress, size: bytes.count)
          return WebPMuxSetChunk(mux, name, &chunk, 1)
        }
        guard status == WEBP_MUX_OK else { throw Failure.encodingFailed }
      }
      var assembled = WebPData()
      defer { WebPDataClear(&assembled) }
      guard WebPMuxAssemble(mux, &assembled) == WEBP_MUX_OK, let bytes = assembled.bytes
      else { throw Failure.encodingFailed }
      guard assembled.size <= maxBytes else { throw Failure.sizeLimit }
      return Data(bytes: bytes, count: assembled.size)
    }
  }

  private final class BoundedOutput {
    private var data = Data()
    private var exceededLimit = false

    func append(_ bytes: UnsafeRawPointer, count: Int) -> Bool {
      guard !Task.isCancelled, !exceededLimit else { return false }
      guard count <= ImageUploadProcessing.maxBytes - data.count else {
        exceededLimit = true
        return false
      }
      data.append(bytes.assumingMemoryBound(to: UInt8.self), count: count)
      return true
    }

    func finish(succeeded: Bool) throws -> Data {
      try Task.checkCancellation()
      guard !exceededLimit else { throw Failure.sizeLimit }
      guard succeeded, !data.isEmpty else { throw Failure.encodingFailed }
      return data
    }
  }
}
