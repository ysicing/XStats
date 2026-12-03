// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Cleaner
import Foundation
import Localization
import SwiftUI
import Testing
@testable import XStatsUI

@MainActor
struct MoleControllerTests {
  @Test func administratorAccessRequiresConfirmationAndIsSharedByCleanupCommands() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let requests = MoleAuthorizationRequests()
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, command, requested, _ in
        await requests.append(command, requested)
        return 0
      })
    await controller.refreshAvailability()
    #expect(!controller.requestsAdministratorAccess)
    controller.scan()
    await controller.waitForExit()
    controller.requestExecution()
    controller.confirmExecution()
    await controller.waitForExit()
    #expect(await requests.commands == [.scan, .clean])
    #expect(await requests.values == [false, false])

    controller.setAdministratorAccessRequested(true)
    #expect(controller.isConfirmingAdministratorAccess && !controller.requestsAdministratorAccess)
    controller.cancelAdministratorAccessConfirmation()
    controller.confirmAdministratorAccess()
    #expect(!controller.requestsAdministratorAccess)
    controller.setAdministratorAccessRequested(true)
    controller.confirmAdministratorAccess()
    #expect(controller.requestsAdministratorAccess && !controller.isConfirmingAdministratorAccess)
    #expect(await requests.commands == [.scan, .clean])
    controller.scan()
    await controller.waitForExit()
    controller.requestExecution()
    #expect(controller.isConfirming)
    controller.confirmExecution()
    await controller.waitForExit()
    #expect(await requests.values == [false, false, true, true])
    controller.setAdministratorAccessRequested(false)
    #expect(!controller.requestsAdministratorAccess && !controller.isConfirmingAdministratorAccess)
    controller.scan()
    await controller.waitForExit()
    #expect(await requests.values == [false, false, true, true, false])
  }

  @Test func authorizationChangesInvalidateCleanupConfirmation() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let requests = MoleAuthorizationRequests()
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, command, requested, _ in
        await requests.append(command, requested)
        return 0
      })
    await controller.refreshAvailability()
    controller.requestExecution()
    controller.setAdministratorAccessRequested(true)
    controller.confirmAdministratorAccess()
    controller.confirmExecution()
    #expect(!controller.isRunning && !controller.isConfirming)
    #expect(await requests.values.isEmpty)
    controller.requestExecution()
    controller.setAdministratorAccessRequested(false)
    controller.confirmExecution()
    #expect(await requests.values.isEmpty)
    controller.requestExecution()
    controller.confirmExecution()
    await controller.waitForExit()
    #expect(await requests.values == [false])
  }

  @Test func leavingPageRevokesPendingAuthorizationConfirmation() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") })
    await controller.refreshAvailability()
    controller.setAdministratorAccessRequested(true)
    controller.cancelConfirmation()
    controller.confirmAdministratorAccess()
    #expect(!controller.requestsAdministratorAccess && !controller.isConfirmingAdministratorAccess)
    controller.setAdministratorAccessRequested(true)
    controller.selectWorkflow(.optimize)
    controller.confirmAdministratorAccess()
    #expect(!controller.requestsAdministratorAccess && !controller.isConfirmingAdministratorAccess)
  }

  @Test func authorizationChoiceCannotChangeDuringRunAndDoesNotApplyToOptimization() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let gate = MoleRunGate()
    let requests = MoleAuthorizationRequests()
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, command, requested, _ in
        await requests.append(command, requested)
        await gate.wait()
        return 0
      })
    await controller.refreshAvailability()
    controller.setAdministratorAccessRequested(true)
    controller.confirmAdministratorAccess()
    controller.scan()
    await gate.waitForStart()
    controller.setAdministratorAccessRequested(false)
    #expect(controller.requestsAdministratorAccess)
    await gate.release()
    await controller.waitForExit()
    controller.selectWorkflow(.optimize)
    controller.scan()
    await controller.waitForExit()
    controller.requestExecution()
    controller.confirmExecution()
    await controller.waitForExit()
    #expect(await requests.values == [true, false, false])
  }

  @Test func preinstallDetectionCannotOverwriteInstalledMole() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let detections = MoleCommands()
    let gate = MoleRunGate()
    let controller = MoleController(
      settings: fixture.settings,
      detect: {
        if await detections.values.isEmpty {
          await detections.append(.scan)
          await gate.wait()
          return nil
        }
        return URL(fileURLWithPath: "/fixture/mo")
      },
      findBrew: { URL(fileURLWithPath: "/fixture/brew") },
      run: { _, _, _, _ in 0 })
    let refresh = Task { await controller.refreshAvailability() }
    await gate.waitForStart()
    controller.install()
    await controller.waitForExit()
    #expect(controller.executable?.path == "/fixture/mo")
    await gate.release()
    await refresh.value
    #expect(controller.executable?.path == "/fixture/mo")
    #expect(!controller.canInstall && controller.canExecute)
  }

  @Test(arguments: [MoleController.Workflow.clean, .optimize])
  func homebrewWritesAndMoleCommandsAreMutuallyExclusive(workflow: MoleController.Workflow)
    async throws
  {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let operations = HomebrewOperationState()
    let commands = MoleCommands()
    let gate = MoleRunGate()
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      homebrewOperations: operations,
      run: { _, command, _, _ in
        await commands.append(command)
        if !command.isPreview { await gate.wait() }
        return 0
      })
    await controller.refreshAvailability()
    controller.selectWorkflow(workflow)
    #expect(operations.begin())
    #expect(!controller.canStart)
    controller.scan()
    #expect(!controller.isRunning)
    operations.finish()
    await controller.waitForExit()
    controller.scan()
    await controller.waitForExit()
    #expect(operations.begin())
    controller.requestExecution()
    #expect(!controller.isConfirming)
    operations.finish()
    controller.requestExecution()
    #expect(controller.isConfirming)
    #expect(operations.begin())
    controller.confirmExecution()
    #expect(!controller.isRunning)
    operations.finish()
    controller.confirmExecution()
    await gate.waitForStart()
    #expect(operations.isRunning)
    #expect(!operations.begin())
    controller.cancel()
    #expect(operations.isRunning)
    await gate.release()
    await controller.waitForExit()
    #expect(controller.wasCancelled && !operations.isRunning)
    #expect(await commands.values == [workflow.previewCommand, workflow.executionCommand])
  }

  @Test(arguments: [MoleController.Workflow.clean, .optimize], [false, true])
  func previewKeepsHomebrewLockUntilSuccessOrFailure(
    workflow: MoleController.Workflow, fails: Bool
  ) async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let operations = HomebrewOperationState()
    let gate = MoleRunGate()
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      homebrewOperations: operations,
      run: { _, _, _, _ in
        await gate.wait()
        if fails { throw CocoaError(.fileReadUnknown) }
        return 0
      })
    await controller.refreshAvailability()
    controller.selectWorkflow(workflow)
    controller.scan()
    await gate.waitForStart()
    #expect(operations.isRunning && !controller.canStart)
    #expect(!operations.begin())
    await gate.release()
    await controller.waitForExit()
    #expect(!operations.isRunning && controller.canStart)
    #expect(controller.canExecute)
    #expect((controller.failure != nil) == fails)
  }

  @Test func installationStreamsLogsAndDetectsMoleOnlyAfterCompletion() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let commands = MoleCommands()
    let gate = MoleRunGate()
    let operations = HomebrewOperationState()
    let controller = MoleController(
      settings: fixture.settings,
      detect: {
        await commands.values.contains(.install) ? URL(fileURLWithPath: "/fixture/mo") : nil
      },
      findBrew: { URL(fileURLWithPath: "/fixture/brew") },
      homebrewOperations: operations,
      run: { url, command, _, output in
        #expect(url.path == "/fixture/brew" && command == .install)
        await commands.append(command)
        await output(MoleOutput(text: "Installing\n", wasTruncated: false))
        await gate.wait()
        return 0
      })
    controller.install()
    await gate.waitForStart()
    #expect(controller.isRunning && operations.isRunning)
    #expect(controller.output == "Installing\n" && controller.executable == nil)
    #expect(!operations.begin())
    controller.install()
    controller.scan()
    controller.selectWorkflow(.optimize)
    controller.cancelPreview()
    #expect(!controller.isCancelling)
    await gate.release()
    await controller.waitForExit()
    #expect(await commands.values == [.install])
    #expect(controller.executable?.path == "/fixture/mo")
    #expect(controller.exitStatus == 0 && controller.canExecute && !operations.isRunning)
    controller.install()
    #expect(!controller.isRunning)
    #expect(await commands.values == [.install])
  }

  @Test(arguments: [MoleController.Workflow.clean, .optimize], [Int32(0), 1])
  func installationLogStaysInInstaller(
    workflow: MoleController.Workflow, status: Int32
  ) async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let commands = MoleCommands()
    let gate = MoleRunGate()
    let operations = HomebrewOperationState()
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      findBrew: { URL(fileURLWithPath: "/fixture/brew") },
      homebrewOperations: operations,
      run: { _, command, _, output in
        await commands.append(command)
        await output(
          MoleOutput(
            text: command == .install ? "Installation output" : "Preview output",
            wasTruncated: false))
        if command == .install { await gate.wait() }
        return command == .install ? status : 0
      })
    controller.selectWorkflow(workflow)
    let page = MoleCommandView(controller: controller, nativeBusy: false)
    let installer = MoleCommandView(
      controller: controller, nativeBusy: false, installation: true)
    controller.install()
    await gate.waitForStart()
    #expect(installer.showsExecutionLog && !installer.showsIntroduction)
    #expect(page.showsIntroduction && !page.showsExecutionLog)
    #expect(controller.output == "Installation output" && operations.isRunning)
    #expect(!controller.canExecute && !controller.canInstall)
    await gate.release()
    await controller.waitForExit()
    #expect(installer.showsExecutionLog && page.showsIntroduction)
    #expect(!page.showsExecutionLog)
    #expect(controller.output == "Installation output" && controller.exitStatus == status)
    #expect(!operations.isRunning && !controller.isConfirming)
    #expect(await commands.values == [.install])
    if status == 0 {
      // 进入功能页不自动执行；下一次预览才切换到该工作流自己的日志。
      controller.scan()
      await controller.waitForExit()
      #expect(page.showsExecutionLog && !page.showsIntroduction)
      #expect(!installer.showsExecutionLog)
      #expect(controller.output == "Preview output")
      #expect(await commands.values == [.install, workflow.previewCommand])
    }
  }

  @Test func cancelledInstallationLogStaysAvailableInInstaller() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let gate = MoleRunGate()
    let controller = MoleController(
      settings: fixture.settings, detect: { nil },
      findBrew: { URL(fileURLWithPath: "/fixture/brew") },
      run: { _, _, _, output in
        await output(MoleOutput(text: "Installation output", wasTruncated: false))
        await gate.wait()
        return 0
      })
    controller.install()
    await gate.waitForStart()
    controller.cancel()
    await gate.release()
    await controller.waitForExit()
    let installer = MoleCommandView(
      controller: controller, nativeBusy: false, installation: true)
    let page = MoleCommandView(controller: controller, nativeBusy: false)
    #expect(controller.wasCancelled && controller.output == "Installation output")
    #expect(installer.showsExecutionLog && !page.showsExecutionLog)
    #expect(page.showsIntroduction)
    #expect(installer.status == tr("安装已停止"))
  }

  @Test(arguments: [MoleController.Workflow.clean, .optimize])
  func installerDoesNotDisplayPreviousWorkflowLog(workflow: MoleController.Workflow) async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, _, _, output in
        await output(MoleOutput(text: "Preview output", wasTruncated: false))
        return 0
      })
    await controller.refreshAvailability()
    controller.selectWorkflow(workflow)
    controller.scan()
    await controller.waitForExit()
    let page = MoleCommandView(controller: controller, nativeBusy: false)
    let installer = MoleCommandView(
      controller: controller, nativeBusy: false, installation: true)
    #expect(page.showsExecutionLog && !page.showsIntroduction)
    #expect(!installer.showsExecutionLog && !installer.showsIntroduction)
    #expect(controller.output == "Preview output")
  }

  @Test func cancellingPostInstallDetectionRejectsLateResult() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let gate = MoleRunGate()
    let operations = HomebrewOperationState()
    let controller = MoleController(
      settings: fixture.settings,
      detect: {
        await gate.wait()
        return URL(fileURLWithPath: "/fixture/mo")
      },
      findBrew: { URL(fileURLWithPath: "/fixture/brew") },
      homebrewOperations: operations, run: { _, _, _, _ in 0 })
    controller.install()
    await gate.waitForStart()
    controller.cancel()
    #expect(controller.isRunning && operations.isRunning)
    await gate.release()
    await controller.waitForExit()
    #expect(controller.wasCancelled && controller.executable == nil && controller.exitStatus == nil)
    #expect(!controller.canExecute && !operations.isRunning)
  }

  @Test func installationLaunchFailureReleasesHomebrewLock() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let operations = HomebrewOperationState()
    let controller = MoleController(
      settings: fixture.settings, detect: { nil },
      findBrew: { URL(fileURLWithPath: "/fixture/brew") },
      homebrewOperations: operations,
      run: { _, _, _, _ in throw CocoaError(.fileNoSuchFile) })
    controller.install()
    await controller.waitForExit()
    #expect(controller.failure != nil && controller.exitStatus == nil && !controller.canExecute)
    #expect(!controller.isRunning && !operations.isRunning && controller.canInstall)
  }

  @Test func installationCancellationKeepsLockUntilExitAndRejectsLateSuccess() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let gate = MoleRunGate()
    let operations = HomebrewOperationState()
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      findBrew: { URL(fileURLWithPath: "/fixture/brew") },
      homebrewOperations: operations,
      run: { _, _, _, output in
        await gate.wait()
        await output(MoleOutput(text: "late", wasTruncated: false))
        return 0
      })
    controller.install()
    await gate.waitForStart()
    controller.cancel()
    #expect(controller.isRunning && controller.isCancelling && operations.isRunning)
    await gate.release()
    await controller.waitForExit()
    #expect(controller.wasCancelled && controller.executable == nil && controller.output.isEmpty)
    #expect(controller.exitStatus == nil && !operations.isRunning)
  }

  @Test func installationRequiresHomebrewEnabledFeatureAndIdleOperations() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let commands = MoleCommands()
    let operations = HomebrewOperationState()
    var available = false
    let controller = MoleController(
      settings: fixture.settings, detect: { nil },
      findBrew: { available ? URL(fileURLWithPath: "/fixture/brew") : nil },
      homebrewOperations: operations,
      run: { _, command, _, _ in
        await commands.append(command)
        return 0
      })
    controller.install()
    #expect(!controller.isRunning)
    available = true
    #expect(operations.begin())
    controller.install()
    #expect(!controller.isRunning)
    operations.finish()
    fixture.settings.cleanerEnabled = false
    controller.install()
    #expect(!controller.isRunning)
    fixture.settings.cleanerEnabled = true
    controller.nativeIsBusy = { true }
    controller.install()
    #expect(!controller.isRunning)
    #expect(await commands.values.isEmpty)
  }

  @Test(arguments: [Int32(0), 7])
  func unsuccessfulInstallationDoesNotEnableMole(status: Int32) async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let operations = HomebrewOperationState()
    let controller = MoleController(
      settings: fixture.settings, detect: { nil },
      findBrew: { URL(fileURLWithPath: "/fixture/brew") },
      homebrewOperations: operations, run: { _, _, _, _ in status })
    controller.install()
    await controller.waitForExit()
    #expect(controller.executable == nil && !controller.canExecute && !operations.isRunning)
    #expect(controller.exitStatus == status)
    if status == 0 { #expect(controller.failure != nil) }
    #expect(MoleCommandView(controller: controller, nativeBusy: false).status == tr("安装失败"))
  }

  @Test(arguments: [MoleController.Workflow.clean, .optimize])
  func nativeMaintenanceBlocksPreviewAndRechecksExecutionConfirmation(
    workflow: MoleController.Workflow
  ) async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let gate = MoleRunGate()
    let maintenance = MaintenanceController(
      helper: HelperClient(teamIdentifier: nil, service: SystemHelperRegistration()),
      resetThumbnailCache: { await gate.wait() })
    let commands = MoleCommands()
    let mole = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, command, _, _ in
        await commands.append(command)
        return 0
      })
    mole.nativeIsBusy = { maintenance.isBusy }
    await mole.refreshAvailability()
    mole.selectWorkflow(workflow)
    mole.scan()
    await mole.waitForExit()
    mole.requestExecution()
    #expect(mole.isConfirming)

    let reset = Task { await maintenance.resetThumbnails() }
    await gate.waitForStart()
    mole.confirmExecution()
    mole.scan()
    #expect(!mole.isRunning)
    #expect(await commands.values == [workflow.previewCommand])
    mole.cancelConfirmation()
    mole.requestExecution()
    #expect(!mole.isConfirming)

    await gate.release()
    await reset.value
    mole.requestExecution()
    mole.confirmExecution()
    await mole.waitForExit()
    #expect(await commands.values == [workflow.previewCommand, workflow.executionCommand])
  }

  @Test func moleBlocksMaintenanceUntilCancellationActuallyFinishes() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let gate = MoleRunGate()
    let mole = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, _, _, _ in
        await gate.wait()
        return 0
      })
    let maintenance = MaintenanceController(
      helper: HelperClient(teamIdentifier: nil, service: SystemHelperRegistration()),
      resetThumbnailCache: {})
    maintenance.moleIsRunning = { mole.isRunning }
    await mole.refreshAvailability()
    mole.scan()
    await gate.waitForStart()
    await maintenance.resetThumbnails()
    #expect(maintenance.thumbnailOutcome == nil)
    mole.cancel()
    await maintenance.resetThumbnails()
    await maintenance.run(.purgeMemory)
    await maintenance.run(.flushDNS)
    // 无效地址不会触发真实系统操作，但互斥应先于参数处理直接返回。
    await maintenance.setDNSServers(["invalid"], service: "")
    #expect(maintenance.thumbnailOutcome == nil && maintenance.dnsOutcome == nil)
    #expect(maintenance.outcomes.isEmpty && maintenance.running == nil)
    #expect(mole.isRunning && mole.isCancelling)
    await gate.release()
    await mole.waitForExit()
    await maintenance.resetThumbnails()
    #expect(maintenance.thumbnailOutcome?.isError == false)
  }

  @Test func switchingWorkflowClearsLogAndPendingConfirmation() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let commands = MoleCommands()
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, command, _, _ in
        await commands.append(command)
        return 0
      })
    await controller.refreshAvailability()
    controller.scan()
    await controller.waitForExit()
    controller.requestExecution()
    controller.selectWorkflow(.optimize)
    #expect(controller.canExecute && !controller.isConfirming && controller.lastCommand == nil)
    controller.confirmExecution()
    #expect(await commands.values == [.scan])
    controller.scan()
    await controller.waitForExit()
    #expect(controller.canExecute)
    controller.confirmExecution()
    #expect(await commands.values == [.scan, .optimizePreview])
    controller.requestExecution()
    controller.confirmExecution()
    await controller.waitForExit()
    #expect(await commands.values == [.scan, .optimizePreview, .optimize])
  }

  @Test func switchingWorkflowKeepsRunningPreviewAndItsOutput() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let gate = MoleRunGate()
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, _, _, output in
        await gate.wait()
        await output(MoleOutput(text: "late", wasTruncated: false))
        return 0
      })
    await controller.refreshAvailability()
    controller.selectWorkflow(.optimize)
    controller.scan()
    await gate.waitForStart()
    controller.selectWorkflow(.clean)
    #expect(controller.operation == .optimizePreview && !controller.isCancelling)
    #expect(controller.workflow == .optimize)
    await gate.release()
    await controller.waitForExit()
    #expect(controller.canExecute && controller.exitStatus == 0 && controller.output == "late")
  }

  @Test(arguments: [MoleController.Workflow.clean, .optimize])
  func windowCloseStopsPreviewButLetsExecutionFinish(workflow: MoleController.Workflow) async throws
  {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let execution = MoleRunGate()
    let preview = MoleRunGate()
    let previews = MoleCommands()
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, command, _, _ in
        if command.isPreview {
          // 首次预览直接成功，第二次预览阻塞以验证窗口关闭时被停止。
          await previews.append(command)
          if await previews.values.count > 1 { await preview.wait() }
        } else {
          await execution.wait()
        }
        return 0
      })
    await controller.refreshAvailability()
    controller.selectWorkflow(workflow)
    controller.scan()
    await controller.waitForExit()
    controller.requestExecution()
    controller.cancelPreview()
    #expect(!controller.isConfirming)

    controller.requestExecution()
    controller.confirmExecution()
    await execution.waitForStart()
    controller.cancelPreview()
    #expect(controller.isRunning && !controller.isCancelling)
    await execution.release()
    await controller.waitForExit()
    #expect(!controller.wasCancelled && controller.exitStatus == 0)

    controller.scan()
    await preview.waitForStart()
    controller.cancelPreview()
    #expect(controller.isRunning && controller.isCancelling)
    await preview.release()
    await controller.waitForExit()
    #expect(controller.wasCancelled && controller.canExecute)
  }

  @Test func previewSurvivesNavigationAndMinimizationUntilWindowCloses() async throws {
    _ = NSApplication.shared
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let gate = MoleRunGate()
    let model = AppModel(
      settings: fixture.settings, historyURL: nil, magpieClient: UnavailableMagpieClient(),
      networkCacheDefaults: fixture.defaults, fanControl: nil,
      makeMoleController: { homebrewOperations in
        MoleController(
          settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
          homebrewOperations: homebrewOperations,
          run: { _, _, _, output in
            await output(MoleOutput(text: "Mole preview output", wasTruncated: false))
            await gate.wait()
            return 0
          })
      })
    let controller = MainWindowController(model: model)
    controller.show(tab: .cleaner)
    defer { if controller.isOpen { controller.close() } }
    let mole = model.cleaner.mole
    let window = try #require(controller.nsWindow)
    let content = try #require(window.contentView)
    let deadline = ContinuousClock.now + .seconds(2)
    while !mole.canExecute, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(20))
    }
    try #require(mole.canExecute)
    mole.scan()
    await gate.waitForStart()

    controller.windowDidMiniaturize(
      Notification(name: NSWindow.didMiniaturizeNotification, object: window))
    #expect(mole.isRunning && !mole.isCancelling)
    controller.windowDidDeminiaturize(
      Notification(name: NSWindow.didDeminiaturizeNotification, object: window))

    content.layoutSubtreeIfNeeded()
    let log = logScrollView(in: content)
    #expect(log?.window === window)
    model.settings.panelTab = .settingsAbout
    let navigationDeadline = ContinuousClock.now + .seconds(2)
    while log?.window != nil, ContinuousClock.now < navigationDeadline {
      try? await Task.sleep(for: .milliseconds(20))
      content.layoutSubtreeIfNeeded()
    }
    #expect(log?.window == nil)
    #expect(mole.isRunning && !mole.isCancelling)
    #expect(mole.output == "Mole preview output")

    controller.close()
    #expect(!controller.isOpen)
    #expect(mole.isCancelling)
    await gate.release()
    await mole.waitForExit()
    #expect(mole.wasCancelled && !mole.isRunning)
    #expect(mole.output == "Mole preview output")
  }

  @Test func moleExecutionInvalidatesNativeScanButPreviewDoesNot() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let mole = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, _, _, _ in 0 })
    let cleaner = CleanerController(settings: fixture.settings, mole: mole)
    await mole.refreshAvailability()
    cleaner.showPreview([])
    mole.scan()
    await mole.waitForExit()
    #expect(cleaner.lastScan != nil && cleaner.phase == .ready)
    mole.requestExecution()
    mole.confirmExecution()
    await mole.waitForExit()
    // 旧候选不能在切回原生引擎后被当作当前状态；nil 使 scan(ifNeeded:) 重新扫描。
    #expect(cleaner.lastScan == nil && cleaner.phase == .idle && cleaner.scans.isEmpty)
  }

  @Test(arguments: [MoleController.Workflow.clean, .optimize])
  func executionWithoutPreviewRequiresExplicitConfirmation(
    workflow: MoleController.Workflow
  ) async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let commands = MoleCommands()
    let controller = MoleController(
      settings: fixture.settings,
      detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, command, _, _ in
        await commands.append(command)
        return 0
      })
    await controller.refreshAvailability()
    controller.selectWorkflow(workflow)
    controller.confirmExecution()
    #expect(await commands.values.isEmpty)
    controller.requestExecution()
    #expect(controller.isConfirming)
    #expect(await commands.values.isEmpty)
    controller.confirmExecution()
    await controller.waitForExit()
    #expect(await commands.values == [workflow.executionCommand])
    #expect(controller.canExecute && !controller.isConfirming)
    controller.confirmExecution()
    await controller.waitForExit()
    #expect(await commands.values == [workflow.executionCommand])
  }

  @Test(arguments: [MoleCommand.scan, .optimizePreview, .clean, .optimize])
  func cancellationKeepsBusyUntilRunnerReturnsAndRejectsLateSuccess(command: MoleCommand)
    async throws
  {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let gate = MoleRunGate()
    let commands = MoleCommands()
    let operations = HomebrewOperationState()
    let controller = MoleController(
      settings: fixture.settings,
      detect: { URL(fileURLWithPath: "/fixture/mo") },
      homebrewOperations: operations,
      run: { _, command, _, output in
        await commands.append(command)
        await gate.wait()
        await output(MoleOutput(text: "late", wasTruncated: false))
        return 0
      })
    await controller.refreshAvailability()
    controller.selectWorkflow(command == .scan || command == .clean ? .clean : .optimize)
    if command.isPreview {
      controller.scan()
    } else {
      controller.requestExecution()
      controller.confirmExecution()
    }
    await gate.waitForStart()
    #expect(controller.lastCommand == command && operations.isRunning)
    #expect(
      MoleCommandView(controller: controller, nativeBusy: false).status
        == (command.isPreview ? tr("正在预览…") : tr("执行中")))
    controller.cancel()
    #expect(controller.isRunning && controller.isCancelling && !controller.canExecute)
    #expect(MoleCommandView(controller: controller, nativeBusy: false).status == tr("正在停止…"))
    // 直接执行同样须等 runner 收尾，期间不能通过任一入口启动第二条命令。
    controller.scan()
    controller.requestExecution()
    controller.confirmExecution()
    #expect(!controller.isConfirming && operations.isRunning)
    #expect(await commands.values == [command])
    await gate.release()
    await controller.waitForExit()
    #expect(!controller.isRunning && controller.wasCancelled && !operations.isRunning)
    #expect(controller.exitStatus == nil && controller.canExecute && controller.output.isEmpty)
    let expectedStatus =
      command.isPreview
      ? tr("预览已取消")
      : (command == .clean ? tr("已停止，已清理部分不会恢复") : tr("已停止，已完成的优化不会撤销"))
    #expect(MoleCommandView(controller: controller, nativeBusy: false).status == expectedStatus)
  }

  @Test(arguments: [MoleController.Workflow.clean, .optimize])
  func missingExecutableAndDisabledFeatureBlockCommands(
    workflow: MoleController.Workflow
  ) async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let commands = MoleCommands()
    let missing = MoleController(settings: fixture.settings, detect: { nil })
    await missing.refreshAvailability()
    missing.selectWorkflow(workflow)
    missing.scan()
    #expect(missing.executable == nil && !missing.isRunning)
    missing.requestExecution()
    missing.confirmExecution()
    #expect(!missing.isConfirming && !missing.isRunning)
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, command, _, _ in
        await commands.append(command)
        return 7
      })
    await controller.refreshAvailability()
    controller.selectWorkflow(workflow)
    controller.scan()
    await controller.waitForExit()
    #expect(controller.exitStatus == 7 && controller.canExecute)
    controller.requestExecution()
    controller.confirmExecution()
    await controller.waitForExit()
    #expect(await commands.values == [workflow.previewCommand, workflow.executionCommand])
    fixture.settings.cleanerEnabled = false
    controller.scan()
    controller.requestExecution()
    controller.confirmExecution()
    #expect(!controller.isConfirming && !controller.isRunning)
    #expect(await commands.values == [workflow.previewCommand, workflow.executionCommand])
  }

  @Test func replacingExecutableRequiresNewConfirmation() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let detections = MoleCommands()
    let commands = MoleCommands()
    let controller = MoleController(
      settings: fixture.settings,
      detect: {
        let path = await detections.values.isEmpty ? "/fixture/mo" : "/replacement/mo"
        await detections.append(.scan)
        return URL(fileURLWithPath: path)
      },
      run: { _, command, _, _ in
        await commands.append(command)
        return 0
      })
    await controller.refreshAvailability()
    controller.requestExecution()
    #expect(controller.isConfirming)
    await controller.refreshAvailability()
    #expect(!controller.isConfirming && controller.canExecute)
    controller.confirmExecution()
    await controller.waitForExit()
    #expect(await commands.values.isEmpty)
    controller.requestExecution()
    controller.confirmExecution()
    await controller.waitForExit()
    #expect(await commands.values == [.clean])
  }

  @Test(arguments: [MoleController.Workflow.clean, .optimize])
  func idleActionsFitWindowAndScrollInShortWindowsWithoutStartingWork(
    workflow: MoleController.Workflow
  )
    async throws
  {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, _, _, _ in
        Issue.record("Rendering must not launch a command")
        return 0
      })
    await controller.refreshAvailability()
    controller.selectWorkflow(workflow)
    for direction in [LayoutDirection.leftToRight, .rightToLeft] {
      let view = MoleCommandView(controller: controller, nativeBusy: false)
        .environment(\.layoutDirection, direction)
        .environment(\.isSnapshot, true)
        .preferredColorScheme(.light)
      for size in [
        NSSize(width: 860, height: 600), NSSize(width: 340, height: 380),
        NSSize(width: 340, height: 160),
      ] {
        let host = NSHostingView(
          rootView: view.frame(width: size.width, height: size.height, alignment: .topLeading)
            .background(DS.Palette.background))
        #expect(host.fittingSize == size)
        let window = NSWindow(
          contentRect: NSRect(origin: .zero, size: size),
          styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let scroll = try #require(logScrollView(in: host))
        let document = try #require(scroll.documentView)
        #expect(document.bounds.width <= scroll.bounds.width + 2)
        if size.height < 200 {
          #expect(document.bounds.height > scroll.documentVisibleRect.height)
        } else {
          #expect(document.bounds.height <= scroll.documentVisibleRect.height + 2)
        }
        #expect(controller.lastCommand == nil && !controller.isRunning && controller.canExecute)
        if let path = ProcessInfo.processInfo.environment["XSTATS_CLEANER_PREVIEW_DIR"] {
          let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
          host.cacheDisplay(in: host.bounds, to: bitmap)
          let directory = URL(fileURLWithPath: path, isDirectory: true)
          try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
          let name =
            "mole-idle-\(workflow)-\(direction == .leftToRight ? "ltr" : "rtl")-\(Int(size.width))x\(Int(size.height)).png"
          try #require(bitmap.representation(using: .png, properties: [:])).write(
            to: directory.appendingPathComponent(name))
        }
      }
    }
  }

  @Test func engineRequiresInstalledMoleAndDoesNotStartNativeScan() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let mole = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, _, _, _ in 0 })
    let cleaner = CleanerController(settings: fixture.settings, mole: mole)
    cleaner.selectEngine(.mole)
    #expect(cleaner.engine == .native)
    await mole.refreshAvailability()
    cleaner.updateEngineAvailability()
    #expect(cleaner.engine == .mole)
    cleaner.scan()
    #expect(cleaner.phase == .idle)
    cleaner.selectEngine(.native)
    #expect(cleaner.engine == .native)
    await mole.refreshAvailability()
    cleaner.updateEngineAvailability()
    #expect(cleaner.engine == .native)
  }

  @Test func missingMoleKeepsNativeWithoutStartingWork() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let mole = MoleController(
      settings: fixture.settings, detect: { nil },
      run: { _, _, _, _ in
        Issue.record("检测可用性不应执行命令")
        return 0
      })
    let cleaner = CleanerController(
      settings: fixture.settings, mole: mole,
      scanOperation: { _, _ in
        Issue.record("检测可用性不应启动原生扫描")
        return (nil, [])
      })
    await mole.refreshAvailability()
    cleaner.updateEngineAvailability()
    #expect(cleaner.engine == .native && cleaner.phase == .idle && !mole.isRunning)
  }

  @Test(arguments: [CleanerController.Engine.native, .mole])
  func temporaryMoleAbsencePreservesManualEngine(engine: CleanerController.Engine) async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let detections = MoleCommands()
    let mole = MoleController(
      settings: fixture.settings,
      detect: {
        let count = await detections.values.count
        await detections.append(.scan)
        return count == 1 ? nil : URL(fileURLWithPath: "/fixture/mo")
      },
      run: { _, _, _, _ in
        Issue.record("引擎切换不应执行命令")
        return 0
      })
    let cleaner = CleanerController(settings: fixture.settings, mole: mole)
    await mole.refreshAvailability()
    cleaner.updateEngineAvailability()
    #expect(cleaner.engine == .mole)
    cleaner.selectEngine(engine)
    await mole.refreshAvailability()
    cleaner.updateEngineAvailability()
    #expect(cleaner.engine == .native)
    await mole.refreshAvailability()
    cleaner.updateEngineAvailability()
    #expect(cleaner.engine == engine && !mole.isRunning)
  }

  @Test(arguments: [false, true])
  func installationUpdatesDefaultWithoutOverridingManualEngine(manuallySelectsNative: Bool)
    async throws
  {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let gate = MoleRunGate()
    let commands = MoleCommands()
    let mole = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      findBrew: { URL(fileURLWithPath: "/fixture/brew") },
      run: { _, command, _, _ in
        await commands.append(command)
        await gate.wait()
        return 0
      })
    let cleaner = CleanerController(settings: fixture.settings, mole: mole)
    if manuallySelectsNative { cleaner.selectEngine(.native) }
    mole.install()
    await gate.waitForStart()
    cleaner.updateEngineAvailability()
    cleaner.selectEngine(.mole)
    #expect(cleaner.engine == .native && mole.isRunning)
    await gate.release()
    await mole.waitForExit()
    cleaner.updateEngineAvailability()
    #expect(cleaner.engine == (manuallySelectsNative ? .native : .mole))
    #expect(await commands.values == [.install])
    #expect(cleaner.phase == .idle && !mole.isConfirming)
  }

  @Test func defaultEngineSwitchCancelsScanAndPreservesBusyGuardUntilExit() async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let gate = MoleRunGate()
    let mole = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, _, _, _ in
        Issue.record("原生扫描退出前不应执行 Mole")
        return 0
      })
    let cleaner = CleanerController(
      settings: fixture.settings, mole: mole,
      scanOperation: { _, _ in
        await gate.wait()
        return (nil, [])
      })
    cleaner.scan()
    await gate.waitForStart()
    await mole.refreshAvailability()
    cleaner.updateEngineAvailability()
    #expect(cleaner.engine == .mole && cleaner.isBusy && cleaner.isCancelling)
    #expect(!mole.canStart)
    mole.scan()
    #expect(!mole.isRunning)
    await gate.release()
    await cleaner.waitForExit()
    #expect(!cleaner.isBusy && !cleaner.isCancelling && cleaner.lastScan == nil)
    #expect(mole.canStart)
  }

  @Test(arguments: [MoleCommand.scan, .clean], [LayoutDirection.leftToRight, .rightToLeft])
  func runningCleanupActionsRenderInBothDirections(command: MoleCommand, direction: LayoutDirection)
    async throws
  {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let gate = MoleRunGate()
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, _, _, output in
        await output(MoleOutput(text: "fixture output\n", wasTruncated: false))
        await gate.wait()
        return 0
      })
    await controller.refreshAvailability()
    if command.isPreview {
      controller.scan()
    } else {
      controller.requestExecution()
      controller.confirmExecution()
    }
    await gate.waitForStart()
    do {
      for width in [340.0, 860.0] {
        let size = NSSize(width: width, height: 380)
        let host = NSHostingView(
          rootView: MoleCommandView(controller: controller, nativeBusy: false)
            .environment(\.layoutDirection, direction)
            .environment(\.isSnapshot, true)
            .preferredColorScheme(.light)
            .frame(width: size.width, height: size.height)
            .background(DS.Palette.background))
        let window = NSWindow(
          contentRect: NSRect(origin: NSPoint(x: -10_000, y: -10_000), size: size),
          styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize == size)
        #expect(controller.isRunning && !controller.canExecute)
        if let path = ProcessInfo.processInfo.environment["XSTATS_CLEANER_PREVIEW_DIR"] {
          let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
          host.cacheDisplay(in: host.bounds, to: bitmap)
          let directory = URL(fileURLWithPath: path, isDirectory: true)
          try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
          let name =
            "mole-running-\(command)-\(direction == .leftToRight ? "ltr" : "rtl")-\(Int(width)).png"
          try #require(bitmap.representation(using: .png, properties: [:])).write(
            to: directory.appendingPathComponent(name))
        }
      }
    } catch {
      controller.cancel()
      await gate.release()
      await controller.waitForExit()
      throw error
    }
    await gate.release()
    await controller.waitForExit()
  }

  @Test(arguments: [MoleCommand.scan, .optimizePreview, .install])
  func consoleRendersLongOutputInBothDirectionsWithoutLaunchingCommands(
    command: MoleCommand
  ) async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      findBrew: { URL(fileURLWithPath: "/fixture/brew") },
      run: { _, _, _, output in
        await output(
          MoleOutput(
            text: String(repeating: "Mole · Bereinigung · تنظيف · 扫描\n", count: 500),
            wasTruncated: true))
        return 0
      })
    if command == .install {
      controller.install()
    } else {
      await controller.refreshAvailability()
      controller.selectWorkflow(command == .scan ? .clean : .optimize)
      controller.scan()
    }
    await controller.waitForExit()
    for direction in [LayoutDirection.leftToRight, .rightToLeft] {
      let host = NSHostingView(
        rootView: MoleCommandView(
          controller: controller, nativeBusy: false, installation: command == .install
        )
        .environment(\.layoutDirection, direction)
        .environment(\.isSnapshot, true)
        .preferredColorScheme(.light)
        .frame(width: 860, height: 600)
        .background(DS.Palette.background))
      #expect(host.fittingSize == NSSize(width: 860, height: 600))
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 860, height: 600),
        styleMask: .borderless, backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      defer { window.close() }
      window.appearance = NSAppearance(named: .aqua)
      window.contentView = host
      host.layoutSubtreeIfNeeded()
      let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      if let path = ProcessInfo.processInfo.environment["XSTATS_CLEANER_PREVIEW_DIR"] {
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let name = "mole-\(command)-\(direction == .leftToRight ? "ltr" : "rtl").png"
        try #require(bitmap.representation(using: .png, properties: [:])).write(
          to: directory.appendingPathComponent(name))
      }
    }
    #expect(controller.exitStatus == 0 && !controller.isRunning)
  }

  @Test(
    arguments: [MoleCommand.scan, .optimizePreview, .clean, .optimize, .install],
    [0, 1, -1])
  func logStatusDescribesOperationResult(command: MoleCommand, result: Int) async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      findBrew: { URL(fileURLWithPath: "/fixture/brew") },
      run: { _, _, _, _ in
        if result == -1 { throw CocoaError(.fileReadUnknown) }
        return Int32(result)
      })
    if command == .install {
      controller.install()
    } else {
      await controller.refreshAvailability()
      controller.selectWorkflow(command == .scan || command == .clean ? .clean : .optimize)
      if command.isPreview {
        controller.scan()
      } else {
        controller.requestExecution()
        controller.confirmExecution()
      }
    }
    await controller.waitForExit()
    let expected: String
    switch command {
    case .scan, .optimizePreview: expected = result == 0 ? tr("预览已完成") : tr("预览失败")
    case .clean: expected = result == 0 ? tr("清理命令已完成") : tr("清理失败")
    case .optimize: expected = result == 0 ? tr("优化命令已完成") : tr("优化失败")
    case .install: expected = result == 0 ? tr("安装已完成") : tr("安装失败")
    }
    #expect(MoleCommandView(controller: controller, nativeBusy: false).status == expected)
  }

  @Test(arguments: [0, 2, 500], [LayoutDirection.leftToRight, .rightToLeft])
  func logHeightFitsContentWithinAvailableSpace(lines: Int, direction: LayoutDirection)
    async throws
  {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, command, _, output in
        await output(
          MoleOutput(
            text: String(repeating: "Mole output\n", count: command == .clean ? 2 : lines),
            wasTruncated: false))
        return 0
      })
    await controller.refreshAvailability()
    controller.scan()
    await controller.waitForExit()
    let host = NSHostingView(
      rootView: MoleCommandView(controller: controller, nativeBusy: false)
        .environment(\.layoutDirection, direction)
        .environment(\.isSnapshot, true)
        .preferredColorScheme(.light)
        .frame(width: 860, height: 600, alignment: .topLeading)
        .background(DS.Palette.background))
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 860, height: 600),
      styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let log = try #require(logScrollView(in: host))
    let deadline = ContinuousClock.now + .seconds(2)
    while ContinuousClock.now < deadline {
      let height = log.bounds.height
      let fitsContent =
        log.documentVisibleRect.height + 2 >= (log.documentView?.bounds.height ?? .infinity)
      if lines < 3
        ? (height > 24 && height < 120 && fitsContent) : (height > 300 && height < 560)
      {
        break
      }
      try await Task.sleep(for: .milliseconds(20))
      host.layoutSubtreeIfNeeded()
    }
    if lines < 3 {
      #expect(log.bounds.height > 24 && log.bounds.height < 120)
      #expect(
        log.documentVisibleRect.height + 2 >= (try #require(log.documentView)).bounds.height)
    } else {
      #expect(log.bounds.height > 300 && log.bounds.height < 560)
      #expect(try #require(log.documentView).bounds.height > log.bounds.height)
      // 不重建视图，验证下一次短命令能从长日志高度收回。
      controller.requestExecution()
      controller.confirmExecution()
      await controller.waitForExit()
      let shrinkDeadline = ContinuousClock.now + .seconds(2)
      while log.bounds.height >= 120, ContinuousClock.now < shrinkDeadline {
        try await Task.sleep(for: .milliseconds(20))
        host.layoutSubtreeIfNeeded()
      }
      #expect(log.bounds.height > 24 && log.bounds.height < 120)
    }
    if let path = ProcessInfo.processInfo.environment["XSTATS_CLEANER_PREVIEW_DIR"], lines == 2 {
      let directory = URL(fileURLWithPath: path, isDirectory: true)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      let name = "mole-short-\(direction == .leftToRight ? "ltr" : "rtl").png"
      try #require(bitmap.representation(using: .png, properties: [:])).write(
        to: directory.appendingPathComponent(name))
    }
  }

  @Test(arguments: [LayoutDirection.leftToRight, .rightToLeft])
  func completedLogFollowsOutputAfterMountAndResize(direction: LayoutDirection) async throws {
    let fixture = try MoleControllerFixture()
    defer { fixture.remove() }
    let controller = MoleController(
      settings: fixture.settings, detect: { URL(fileURLWithPath: "/fixture/mo") },
      run: { _, _, _, output in
        await output(
          MoleOutput(
            text: (1...500).map { "line \($0)" }.joined(separator: "\n"),
            wasTruncated: false))
        return 0
      })
    await controller.refreshAvailability()
    controller.scan()
    await controller.waitForExit()
    let host = NSHostingView(
      rootView: MoleCommandView(controller: controller, nativeBusy: false)
        .environment(\.layoutDirection, direction)
        .environment(\.isSnapshot, true)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
    host.frame = NSRect(x: 0, y: 0, width: 860, height: 600)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 860, height: 600),
      styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    let log = try #require(logScrollView(in: host))
    let document = try #require(log.documentView)
    // scrollTo 的锚点在末行之后，文档底部还保留 s3 内边距。
    let endOfOutput = document.bounds.maxY - DS.Space.s3
    let deadline = ContinuousClock.now + .seconds(2)
    while log.documentVisibleRect.maxY < endOfOutput - 2,
      ContinuousClock.now < deadline
    {
      try await Task.sleep(for: .milliseconds(20))
      host.layoutSubtreeIfNeeded()
    }
    #expect(document.bounds.height > log.documentVisibleRect.height)
    #expect(log.documentVisibleRect.maxY >= endOfOutput - 2)
    for height in [360.0, 720.0, 480.0] {
      window.setContentSize(NSSize(width: 860, height: height))
      host.layoutSubtreeIfNeeded()
      let resizeDeadline = ContinuousClock.now + .seconds(2)
      while log.documentVisibleRect.maxY < endOfOutput - 2,
        ContinuousClock.now < resizeDeadline
      {
        try await Task.sleep(for: .milliseconds(20))
        host.layoutSubtreeIfNeeded()
      }
      #expect(log.documentVisibleRect.maxY >= endOfOutput - 2)
    }
  }

}

@MainActor
private func logScrollView(in host: NSView) -> NSScrollView? {
  var pending = [host]
  while let view = pending.popLast() {
    if let scroll = view as? NSScrollView { return scroll }
    pending.append(contentsOf: view.subviews)
  }
  return nil
}

private actor MoleAuthorizationRequests {
  var commands: [MoleCommand] = []
  var values: [Bool] = []
  func append(_ command: MoleCommand, _ requested: Bool) {
    commands.append(command)
    values.append(requested)
  }
}

private actor MoleCommands {
  var values: [MoleCommand] = []
  func append(_ command: MoleCommand) { values.append(command) }
}

private actor MoleRunGate {
  var continuation: CheckedContinuation<Void, Never>?
  var started: CheckedContinuation<Void, Never>?
  var didStart = false
  var released = false
  func wait() async {
    didStart = true
    started?.resume()
    started = nil
    guard !released else { return }
    await withCheckedContinuation { continuation = $0 }
  }
  func waitForStart() async {
    guard !didStart else { return }
    await withCheckedContinuation { started = $0 }
  }
  func release() {
    released = true
    continuation?.resume()
    continuation = nil
  }
}

@MainActor
private struct MoleControllerFixture {
  let suite = "MoleControllerTests.\(UUID())"
  let defaults: UserDefaults
  let settings: AppSettings
  init() throws {
    defaults = try #require(UserDefaults(suiteName: suite))
    settings = AppSettings(defaults: defaults)
    settings.cleanerEnabled = true
  }
  func remove() { defaults.removePersistentDomain(forName: suite) }
}
