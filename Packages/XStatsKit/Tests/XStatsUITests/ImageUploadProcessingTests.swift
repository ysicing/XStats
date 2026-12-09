// SPDX-License-Identifier: AGPL-3.0-or-later

import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import XStatsUI

struct ImageUploadProcessingTests {
  @Test func detailedThumbnailFitsHistoryBudgetAndPreservesTransparency() throws {
    let size = 72
    var state: UInt32 = 1
    let pixels = Data(
      (0..<(size * size * 4)).map { _ -> UInt8 in
        state = state &* 1_664_525 &+ 1_013_904_223
        return UInt8(truncatingIfNeeded: state >> 24)
      })
    let provider = try #require(CGDataProvider(data: pixels as CFData))
    let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let image = try #require(
      CGImage(
        width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
        space: colorSpace, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    let png = try fixture(type: .png, images: [image])
    #expect(png.count > 10 * 1024)

    let thumbnail = try #require(ImageUploadProcessing.thumbnail(for: png))
    #expect(thumbnail.count <= 10 * 1024)
    let source = try #require(CGImageSourceCreateWithData(thumbnail as CFData, nil))
    let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(decoded.width == decoded.height)
    #expect(decoded.width < size)
    #expect([.first, .last, .premultipliedFirst, .premultipliedLast].contains(decoded.alphaInfo))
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
