// SPDX-License-Identifier: AGPL-3.0-or-later

import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import XStatsUI

struct ImageUploadProcessingTests {
  @Test func detailedThumbnailFitsHistoryBudgetAndPreservesTransparency() throws {
    let image = try noiseImage(width: 72, height: 60, opaque: false)
    let png = try fixture(type: .png, images: [image])
    #expect(png.count > 10 * 1024)

    let thumbnail = try #require(ImageUploadProcessing.thumbnail(for: png))
    #expect(thumbnail.count <= 10 * 1024)
    let source = try #require(CGImageSourceCreateWithData(thumbnail as CFData, nil))
    let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(decoded.width == 48)
    #expect(decoded.height == 40)
    #expect([.first, .last, .premultipliedFirst, .premultipliedLast].contains(decoded.alphaInfo))
  }

  @Test(arguments: [ImageUploadOutputFormat.jpeg, .webp])
  func strippingMetadataKeepsLossyOriginalWithinSizeBudget(_ format: ImageUploadOutputFormat)
    throws
  {
    let image = try noiseImage(width: 256, height: 192, opaque: true)
    let original = try ImageUploadProcessing.prepare(
      image: image, options: .init(format: format, quality: 0.9))
    let output = try ImageUploadProcessing.prepare(data: original.data, options: .init())

    #expect(output.contentType == original.contentType)
    #expect(output.data.count < original.data.count * 3 / 2)
    if format == .webp {
      // 不透明有损 WebP 使用 VP8 块，VP8L 会把源图重新编码成无损。
      #expect(output.data.dropFirst(12).prefix(4).elementsEqual("VP8 ".utf8))
    }
  }

  @Test func strippingMetadataKeepsLosslessWebPLossless() throws {
    // 8×8 的双色 VP8L 图片。
    let original = try #require(
      Data(base64Encoded: "UklGRiIAAABXRUJQVlA4TBYAAAAvB8ABAA/wlKkjcd8kdf5jCa2K6H8A"))
    let output = try ImageUploadProcessing.prepare(data: original, options: .init())
    #expect(output.contentType == "image/webp")
    #expect(output.data.dropFirst(12).prefix(4).elementsEqual("VP8L".utf8))
  }

  @Test(arguments: [false, true])
  func jpegCompositesAlphaOnWhiteWithAndWithoutMetadata(_ stripsMetadata: Bool) throws {
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let canvas = try #require(
      CGContext(
        data: nil, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 256,
        space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    canvas.clear(CGRect(x: 0, y: 0, width: 64, height: 32))
    canvas.setFillColor(red: 0, green: 0, blue: 0, alpha: 0.5)
    canvas.fill(CGRect(x: 32, y: 0, width: 32, height: 32))
    let image = try #require(canvas.makeImage())
    let options = ImageUploadProcessingOptions(
      format: .jpeg, removesCaptureMetadata: stripsMetadata)
    let png = try fixture(type: .png, images: [image])
    let screenshot = try ImageUploadProcessing.prepare(image: image, options: options)
    let upright = try ImageUploadProcessing.prepare(data: png, options: options)
    let artist = "Fixture Artist"
    let tiff = try fixture(
      type: .tiff, images: [image],
      properties: [
        kCGImagePropertyOrientation as String: 6,
        kCGImagePropertyTIFFDictionary as String: [kCGImagePropertyTIFFArtist as String: artist],
      ])
    let rotated = try ImageUploadProcessing.prepare(data: tiff, options: options)

    for (output, isRotated) in [(screenshot, false), (upright, false), (rotated, true)] {
      let source = try #require(CGImageSourceCreateWithData(output.data as CFData, nil))
      let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
      #expect(decoded.width == (isRotated ? 32 : 64))
      #expect(decoded.height == (isRotated ? 64 : 32))
      let first = try redSample(in: decoded, x: 16, y: 16, space: colorSpace)
      let second = try redSample(
        in: decoded, x: isRotated ? 16 : 48, y: isRotated ? 48 : 16, space: colorSpace)
      #expect(max(first, second) > 245)
      #expect((100...200).contains(min(first, second)))
      if isRotated {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        let tiffProperties = properties?[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
        #expect(
          (tiffProperties?[kCGImagePropertyTIFFArtist as String] as? String)
            == (stripsMetadata ? nil : artist))
      }
    }
  }

  @Test(arguments: [ImageUploadOutputFormat.jpeg, .png, .avif])
  func nativeFormatsEncodeAndDecodeWhenTheSystemSupportsThem(_ format: ImageUploadOutputFormat)
    throws
  {
    let image = try sampleImage(gray: 0.5)
    let options = ImageUploadProcessingOptions(format: format, removesCaptureMetadata: true)
    guard format.isAvailable else {
      #expect(format == .avif)
      #expect(throws: ImageUploadProcessing.Failure.formatUnavailable) {
        try ImageUploadProcessing.prepare(image: image, options: options)
      }
      return
    }
    let result = try ImageUploadProcessing.prepare(image: image, options: options)
    let source = try #require(CGImageSourceCreateWithData(result.data as CFData, nil))
    let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(result.contentType == "image/\(format.rawValue)")
    #expect(decoded.width == image.width)
    #expect(decoded.height == image.height)
  }

  @Test func webPPreservesDisplayOrientationAndHonorsMetadataPreference() throws {
    let image = try sampleImage(gray: 0.75)
    let captureDate = "2026:12:09 12:34:56"
    let jpeg = try fixture(
      type: .jpeg, images: [image],
      properties: [
        kCGImagePropertyOrientation as String: 6,
        kCGImagePropertyExifDictionary as String: [
          kCGImagePropertyExifDateTimeOriginal as String: captureDate
        ],
        kCGImagePropertyGPSDictionary as String: [
          kCGImagePropertyGPSLatitude as String: 1.25,
          kCGImagePropertyGPSLatitudeRef as String: "N",
          kCGImagePropertyGPSLongitude as String: 2.5,
          kCGImagePropertyGPSLongitudeRef as String: "E",
        ],
      ])
    let original = try ImageUploadProcessing.prepare(
      data: jpeg, options: .init(removesCaptureMetadata: false))
    #expect(original.data == jpeg)

    let defaultOutput = try ImageUploadProcessing.prepare(
      data: jpeg, options: ImageUploadTarget().processing)
    #expect(defaultOutput.contentType == "image/jpeg")
    let jpegSource = try #require(CGImageSourceCreateWithData(defaultOutput.data as CFData, nil))
    let properties = try #require(
      CGImageSourceCopyPropertiesAtIndex(jpegSource, 0, nil) as? [String: Any])
    #expect(properties[kCGImagePropertyGPSDictionary as String] == nil)
    let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any]
    #expect(exif?[kCGImagePropertyExifDateTimeOriginal as String] == nil)

    let kept = try ImageUploadProcessing.prepare(
      data: jpeg, options: .init(format: .webp, removesCaptureMetadata: false))
    #expect(kept.contentType == "image/webp")
    #expect(kept.fileExtension == "webp")
    #expect(kept.data.range(of: Data("EXIF".utf8)) != nil)
    #expect(kept.data.range(of: Data(captureDate.utf8)) != nil)

    let stripped = try ImageUploadProcessing.prepare(data: jpeg, options: .init(format: .webp))
    #expect(stripped.data.range(of: Data("EXIF".utf8)) == nil)
    #expect(stripped.data.range(of: Data("XMP ".utf8)) == nil)
    for output in [defaultOutput, kept, stripped] {
      let source = try #require(CGImageSourceCreateWithData(output.data as CFData, nil))
      let pixels = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
      #expect(pixels.width == image.height)
      #expect(pixels.height == image.width)
    }
  }

  @Test func animatedOriginalPassesThroughAndConversionRejectsFrameLoss() throws {
    let gif = try fixture(
      type: .gif, images: [sampleImage(gray: 0.25), sampleImage(gray: 0.75)])
    let original = try ImageUploadProcessing.prepare(
      data: gif, options: .init(removesCaptureMetadata: false))
    #expect(original.data == gif)
    #expect(throws: ImageUploadProcessing.Failure.multipleFrames) {
      try ImageUploadProcessing.prepare(
        data: gif, options: .init(format: .png, removesCaptureMetadata: false))
    }
    #expect(throws: ImageUploadProcessing.Failure.multipleFrames) {
      try ImageUploadProcessing.prepare(data: gif, options: .init())
    }
  }

  private func sampleImage(gray: CGFloat) throws -> CGImage {
    let context = try #require(
      CGContext(
        data: nil, width: 12, height: 7, bitsPerComponent: 8, bytesPerRow: 48,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(red: gray, green: gray, blue: gray, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 12, height: 7))
    return try #require(context.makeImage())
  }

  private func noiseImage(width: Int, height: Int, opaque: Bool) throws -> CGImage {
    var state: UInt32 = 1
    let pixels = Data(
      (0..<(width * height * 4)).map { index -> UInt8 in
        state = state &* 1_664_525 &+ 1_013_904_223
        return opaque && index % 4 == 3 ? 255 : UInt8(truncatingIfNeeded: state >> 24)
      })
    let provider = try #require(CGDataProvider(data: pixels as CFData))
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let bitmapInfo = CGBitmapInfo(
      rawValue: (opaque ? CGImageAlphaInfo.noneSkipLast : .last).rawValue)
    return try #require(
      CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: width * 4, space: colorSpace, bitmapInfo: bitmapInfo,
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
  }

  private func redSample(in image: CGImage, x: Int, y: Int, space: CGColorSpace) throws -> UInt8 {
    let pixel = try #require(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
    let context = try #require(
      CGContext(
        data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
        bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue))
    context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    return try #require(context.data).load(as: UInt8.self)
  }

  private func fixture(type: UTType, images: [CGImage], properties: [String: Any] = [:]) throws
    -> Data
  {
    let data = NSMutableData()
    let destination = try #require(
      CGImageDestinationCreateWithData(
        data as CFMutableData, type.identifier as CFString, images.count, nil))
    for image in images {
      CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    }
    try #require(CGImageDestinationFinalize(destination))
    return data as Data
  }
}
