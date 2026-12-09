// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import XStatsUI

struct S3ImageUploadTests {
  @Test func copyFormatCodableRoundTripsSupportedFormatsAndRejectsCustom() throws {
    for format in ImageUploadLinkFormat.allCases {
      let encoded = try JSONEncoder().encode(format)
      #expect(try JSONDecoder().decode(ImageUploadLinkFormat.self, from: encoded) == format)
    }
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode(ImageUploadLinkFormat.self, from: Data(#""custom""#.utf8))
    }
  }

  @Test func signsTheBracketedIPv6AuthorityIncludingThePort() throws {
    let transport = S3ImageUpload(
      endpoint: "http://[::1]:9000", bucket: "images", accessKey: "fixture",
      secretKey: "fixture")
    let (request, _) = try transport.request(
      for: "image.png", contentType: "image/png", data: Data(), date: .now)
    #expect(request.value(forHTTPHeaderField: "Host") == "[::1]:9000")
  }

  @Test func recentUploadsCopyTheSamePublicLinkInFourFormats() throws {
    let address = "https://cdn.example.test/shared%20images/example.png?width=960&fit=cover"
    let link = try #require(URL(string: address))
    #expect(ImageUploadLinkFormat.allCases == [.url, .html, .markdown, .bbcode])
    #expect(ImageUploadLinkFormat.url.render(link) == address)
    #expect(
      ImageUploadLinkFormat.html.render(link)
        == #"<img src="https://cdn.example.test/shared%20images/example.png?width=960&amp;fit=cover" alt="">"#
    )
    #expect(ImageUploadLinkFormat.markdown.render(link) == "![](<\(address)>)")
    #expect(ImageUploadLinkFormat.bbcode.render(link) == "[img]\(address)[/img]")
  }

  @Test func expandsTemplatesUsingTheBytesThatWillBeUploaded() throws {
    var target = ImageUploadTarget()
    target.directory = "截图/{timestamp}"
    target.filenameTemplate = "{shortid}-{md5}"
    let data = Data("sample image bytes".utf8)
    let image = ImageUploadEncodedImage(
      data: data, contentType: "image/webp", fileExtension: "webp")
    let id = try #require(UUID(uuidString: "12345678-9ABC-4567-ABCD-0123456789AB"))
    let date = try Date.ISO8601FormatStyle().parse("2024-07-15T12:30:00Z")
    let key = try target.objectKey(for: image, id: id, date: date)
    #expect(key == "截图/20240715-123000/123456789abc-5e1152f0f9d3a47061693b4fb0c12c00.webp")
    target.filenameTemplate = "{unknown}"
    #expect(throws: S3ImageUpload.Failure.self) {
      try target.objectKey(for: image, id: id, date: date)
    }
  }

  @Test func dateGroupingUsesUTCAndWorksWithEitherFilenameTemplate() throws {
    var target = ImageUploadTarget()
    let image = ImageUploadEncodedImage(
      data: Data("sample image bytes".utf8), contentType: "image/png", fileExtension: "png")
    let id = try #require(UUID(uuidString: "12345678-9ABC-4567-ABCD-0123456789AB"))
    let date = try Date.ISO8601FormatStyle().parse("2026-05-10T00:15:00+08:00")
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    let legacy = try encoder.encode(target)
    #expect(try decoder.decode(ImageUploadTarget.self, from: legacy).dateGrouping == nil)
    #expect(try target.objectKey(for: image, id: id, date: date) == "123456789abc.png")

    target.dateGrouping = .yearMonthDay
    #expect(try target.objectKey(for: image, id: id, date: date) == "2026/05/09/123456789abc.png")

    let hashName = "5e1152f0f9d3a47061693b4fb0c12c00.png"
    target.filenameTemplate = "{md5}"
    #expect(try target.objectKey(for: image, id: id, date: date) == "2026/05/09/\(hashName)")

    target.dateGrouping = .yearMonth
    #expect(try target.objectKey(for: image, id: id, date: date) == "2026/05/\(hashName)")

    target.directory = "screenshots/"
    let saved = try decoder.decode(ImageUploadTarget.self, from: encoder.encode(target))
    #expect(saved == target)
    #expect(
      try saved.objectKey(for: image, id: id, date: date) == "screenshots/2026/05/\(hashName)")
  }

  @Test func encodesObjectPathAndKeepsCDNSuffixOutOfSignedUpload() throws {
    let destination = S3ImageUpload(
      endpoint: "https://minio.example.test", bucket: "images", accessKey: "fixture-key",
      secretKey: "fixture-secret", publicBaseURL: "https://cdn.example.test/images")
    let (request, link) = try destination.request(
      for: "截图/space +#.webp", contentType: "image/webp", data: Data(), date: .now,
      cdnSuffix: "?width=960", preventsOverwrite: true)
    let path = "/images/%E6%88%AA%E5%9B%BE/space%20%2B%23.webp"
    #expect(request.url?.absoluteString == "https://minio.example.test\(path)")
    #expect(link.absoluteString == "https://cdn.example.test\(path)?width=960")
    #expect(request.value(forHTTPHeaderField: "If-None-Match") == "*")
    #expect(
      request.value(forHTTPHeaderField: "Authorization")?.contains(
        "SignedHeaders=host;if-none-match;") == true)
    #expect(throws: S3ImageUpload.Failure.self) {
      try S3ImageUpload.encodedObjectPath("../escape.png")
    }
    #expect(throws: S3ImageUpload.Failure.self) {
      try S3ImageUpload.encodedObjectPath("dir//empty.png")
    }
  }

  @Test func signsPathStylePutAndReturnsSeparatePublicLink() throws {
    let destination = S3ImageUpload(
      endpoint: "http://127.0.0.1:9000", bucket: "example-bucket", region: "us-east-1",
      accessKey: "fixture-key", secretKey: "fixture-secret", sessionToken: "fixture-token",
      publicBaseURL: "https://images.example.com/shared%20pictures/")
    let date = try Date.ISO8601FormatStyle().parse("2024-07-15T12:30:00Z")
    let (request, link) = try destination.request(
      for: "example.png", contentType: "image/png", data: Data("sample image bytes".utf8),
      date: date)

    #expect(request.url?.absoluteString == "http://127.0.0.1:9000/example-bucket/example.png")
    #expect(link.absoluteString == "https://images.example.com/shared%20pictures/example.png")
    #expect(request.httpMethod == "PUT")
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "image/png")
    #expect(request.value(forHTTPHeaderField: "x-amz-security-token") == "fixture-token")
    #expect(
      request.value(forHTTPHeaderField: "Authorization")
        == "AWS4-HMAC-SHA256 Credential=\(destination.accessKey)/20240715/us-east-1/s3/aws4_request, "
        + "SignedHeaders=host;x-amz-content-sha256;x-amz-date;x-amz-security-token, "
        + "Signature=cbc4b5a1aa69cfdedc053005a1c8f6606ebc543b362bbe4c393fb6a449b2efd0")
  }

  @Test func signsR2WithAutoRegionAndNormalizesTheEndpoint() throws {
    let destination = S3ImageUpload(
      endpoint: "HTTPS://ACCOUNT.R2.CLOUDFLARESTORAGE.COM:443/", bucket: "example-bucket",
      region: "us-east-1", accessKey: "fixture-key", secretKey: "fixture-secret",
      publicBaseURL: "https://pub-example.r2.dev", provider: .r2)
    let (request, link) = try destination.request(
      for: "example.png", contentType: "image/png", data: Data(), date: .now)
    #expect(
      request.url?.absoluteString
        == "https://account.r2.cloudflarestorage.com/example-bucket/example.png")
    #expect(link.absoluteString == "https://pub-example.r2.dev/example.png")
    #expect(request.value(forHTTPHeaderField: "Authorization")?.contains("/auto/s3/") == true)
    #expect(request.value(forHTTPHeaderField: "x-amz-security-token") == nil)
  }

  @Test(arguments: ["", "/"])
  func signsMinIOOverTailnetHTTPAndCopiesTheHTTPSCDNLink(_ trailingSlash: String) throws {
    var target = ImageUploadTarget(provider: .minio)
    target.name = "Fixture"
    target.endpoint = "http://100.64.80.10:9090"
    target.bucket = "images"
    target.region = ""
    target.publicBaseURL = "https://cdn.example.com" + trailingSlash
    try target.validate()
    let data = try JSONEncoder().encode(target)
    #expect(try JSONDecoder().decode(ImageUploadTarget.self, from: data) == target)
    let destination = target.transport(
      credentials: .init(accessKey: "fixture-key", secretKey: "fixture-secret"))
    let (request, link) = try destination.request(
      for: "screenshots/example.png", contentType: "image/png", data: Data(), date: .now,
      cdnSuffix: "?width=960")
    #expect(
      request.url?.absoluteString == "http://100.64.80.10:9090/images/screenshots/example.png")
    #expect(request.value(forHTTPHeaderField: "Host") == "100.64.80.10:9090")
    #expect(request.value(forHTTPHeaderField: "Authorization")?.contains("/us-east-1/s3/") == true)
    #expect(
      link.absoluteString == "https://cdn.example.com/images/screenshots/example.png?width=960")
  }

  @Test func preservesAnExplicitMinIOPublicBucketPath() throws {
    let destination = S3ImageUpload(
      endpoint: "http://100.64.80.10:9090", bucket: "images", accessKey: "fixture-key",
      secretKey: "fixture-secret", publicBaseURL: "https://cdn.example.com/assets/images/",
      provider: .minio)
    let urls = try destination.objectURLs(for: "screenshots/example.png", cdnSuffix: "")
    #expect(urls.upload.absoluteString == "http://100.64.80.10:9090/images/screenshots/example.png")
    #expect(
      urls.share.absoluteString == "https://cdn.example.com/assets/images/screenshots/example.png")
  }

  @Test func signsMinIOWithAPunctuatedAccessKey() throws {
    let destination = S3ImageUpload(
      endpoint: "http://100.90.80.31:9000", bucket: "images", accessKey: "fixture/user+tag",
      secretKey: "fixture-secret", provider: .minio)
    let (request, _) = try destination.request(
      for: "example.png", contentType: "image/png", data: Data(), date: .now)
    #expect(
      request.value(forHTTPHeaderField: "Authorization")?
        .hasPrefix("AWS4-HMAC-SHA256 Credential=fixture/user+tag/") == true)
  }

  @Test(arguments: ["", "fixture,key", "fixture=key", "fixture key", "fixture\r\nkey"])
  func rejectsInvalidMinIOAccessKeys(_ accessKey: String) {
    let destination = S3ImageUpload(
      endpoint: "http://100.90.80.31:9000", bucket: "images", accessKey: accessKey,
      secretKey: "fixture-secret", provider: .minio)
    #expect(throws: S3ImageUpload.Failure.invalidCredentials) {
      try destination.validateConfiguration()
    }
  }

  @Test func identifiesWhichStorageFieldPreventsSaving() throws {
    var target = ImageUploadTarget(provider: .minio)
    #expect(throws: S3ImageUpload.Failure.invalidTargetName) { try target.validate() }
    target.name = "Fixture"
    #expect(throws: S3ImageUpload.Failure.invalidEndpoint) { try target.validate() }
    target.endpoint = "http://100.90.80.31:9000"
    #expect(throws: S3ImageUpload.Failure.invalidBucket) { try target.validate() }
    target.bucket = "images"
    target.region = "us/east-1"
    #expect(throws: S3ImageUpload.Failure.invalidRegion) { try target.validate() }
    target.region = ""
    target.publicBaseURL = "http://cdn.example.com"
    #expect(throws: S3ImageUpload.Failure.invalidPublicAddress) { try target.validate() }
    target.publicBaseURL = "https://cdn.example.com"
    try target.validate()
  }

  @Test(arguments: [
    "http://10.0.0.1", "http://100.127.255.254", "http://172.16.0.1", "http://172.31.255.254",
    "http://192.168.0.1",
  ])
  func allowsPrivateHTTPOnlyForTheMinIOPreset(_ endpoint: String) throws {
    var destination = S3ImageUpload(
      endpoint: endpoint, bucket: "images", accessKey: "fixture-key", secretKey: "fixture-secret",
      provider: .minio)
    #expect(destination.isValid)
    for provider in [ImageUploadProvider.r2, .s3Compatible] {
      destination.provider = provider
      #expect(throws: S3ImageUpload.Failure.insecureEndpoint) {
        try destination.objectURLs(for: "example.png", cdnSuffix: "")
      }
    }
  }

  @Test(arguments: [
    "http://100.63.255.254", "http://100.128.0.1", "http://172.32.0.1",
    "http://storage.example.com", "http://192.168.1.5.example.com",
  ])
  func rejectsOtherHTTPAddressesForMinIO(_ endpoint: String) {
    let destination = S3ImageUpload(
      endpoint: endpoint, bucket: "images", accessKey: "fixture-key", secretKey: "fixture-secret",
      provider: .minio)
    #expect(throws: S3ImageUpload.Failure.insecureEndpoint) {
      try destination.objectURLs(for: "example.png", cdnSuffix: "")
    }
  }

  @Test func r2PresetRequiresAPublicAddressEvenForACustomEndpoint() {
    let destination = S3ImageUpload(
      endpoint: "https://r2-gateway.example.com", bucket: "images", accessKey: "fixture-key",
      secretKey: "fixture-secret", provider: .r2)
    #expect(throws: S3ImageUpload.Failure.r2PublicAddress) {
      try destination.objectURLs(for: "example.png", cdnSuffix: "")
    }
  }

  @Test func privateHTTPRequiresHTTPSWhenUsingASessionToken() throws {
    var destination = S3ImageUpload(
      endpoint: "http://100.64.80.10:9000", bucket: "images", accessKey: "fixture-key",
      secretKey: "fixture-secret", sessionToken: "fixture-token", provider: .minio)
    #expect(throws: S3ImageUpload.Failure.insecureSessionToken) {
      try destination.validateConfiguration()
    }
    #expect(throws: S3ImageUpload.Failure.insecureSessionToken) {
      try destination.request(
        for: "example.png", contentType: "image/png", data: Data(), date: .now)
    }
    destination.endpoint = "https://100.64.80.10:9000"
    let (request, _) = try destination.request(
      for: "example.png", contentType: "image/png", data: Data(), date: .now)
    #expect(request.value(forHTTPHeaderField: "x-amz-security-token") == "fixture-token")
  }

  @Test func r2CanStillCopyALoopbackProxyLink() throws {
    let destination = S3ImageUpload(
      endpoint: "https://account.r2.cloudflarestorage.com", bucket: "images",
      accessKey: "fixture-key", secretKey: "fixture-secret",
      publicBaseURL: "http://127.0.0.1:8080/images", provider: .r2)
    let (request, link) = try destination.request(
      for: "example.png", contentType: "image/png", data: Data(), date: .now)
    #expect(request.url?.scheme == "https")
    #expect(link.absoluteString == "http://127.0.0.1:8080/images/example.png")
  }

  @Test(arguments: ["", "https://account.eu.r2.cloudflarestorage.com./example-bucket"])
  func rejectsR2WithoutAPublicAddressWhenSavingOrPreparingARequest(_ publicBaseURL: String) {
    var target = ImageUploadTarget(provider: .r2)
    target.name = "R2"
    target.endpoint = "HTTPS://ACCOUNT.EU.R2.CLOUDFLARESTORAGE.COM.:443/"
    target.bucket = "example-bucket"
    target.region = "auto"
    target.publicBaseURL = publicBaseURL
    let destination = target.transport(
      credentials: ImageUploadCredentials(accessKey: "fixture-key", secretKey: "fixture-secret"))

    #expect(!destination.isValid)
    #expect(throws: S3ImageUpload.Failure.r2PublicAddress) {
      try target.validate()
    }
    #expect(throws: S3ImageUpload.Failure.r2PublicAddress) {
      try destination.request(
        for: "example.png", contentType: "image/png", data: Data(), date: .now)
    }
  }

  @Test(arguments: ["", " \r\n\t"])
  func usesDirectMinIOLinkWhenPublicAddressIsOmitted(_ publicAddress: String) throws {
    let destination = S3ImageUpload(
      endpoint: "https://minio.example.test", bucket: "images", accessKey: "fixture-key",
      secretKey: "fixture-secret", publicBaseURL: publicAddress, provider: .minio)
    let (request, link) = try destination.request(
      for: "example.png", contentType: "image/png", data: Data(), date: .now)
    #expect(request.url == link)
    #expect(link.absoluteString == "https://minio.example.test/images/example.png")
  }

  @Test func rejectsMultilineR2PublicAddress() {
    let destination = S3ImageUpload(
      endpoint: "https://account.r2.cloudflarestorage.com", bucket: "images",
      accessKey: "fixture-key", secretKey: "fixture-secret",
      publicBaseURL: " https://cdn.example.test\r\nhttps://other.example.test\r\n", provider: .r2)
    #expect(throws: S3ImageUpload.Failure.multilinePublicAddress) {
      try destination.validateConfiguration()
    }
  }

  @Test(arguments: [
    "http://storage.example.com", "https://storage.example.com/path",
    "https://fixture-user@storage.example.com", "https://storage.example.com?extra=1",
    "https://storage.example.com#fragment",
  ])
  func rejectsUnsafeOrAmbiguousEndpoint(_ endpoint: String) {
    let destination = S3ImageUpload(
      endpoint: endpoint, bucket: "example-bucket", accessKey: "fixture-key",
      secretKey: "fixture-secret")
    #expect(!destination.isValid)
  }
}
