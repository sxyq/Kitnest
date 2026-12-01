import AppKit
import SwiftUI

// MARK: - 端口占用卡片（网络监测页底部）
//
// UI 目标（2026-10-20 用户需求）：
//   · 一眼看出「哪些端口在监听、被谁占用、是否对局域网开放」；
//   · 与监测页既有语言一致：分区标题 + 玻璃卡片 + 等宽数字；
//   · 380pt 窄窗下不横向溢出：端口固定列、协议徽标、进程名可截断、地址右对齐；
//   · 默认只列 6 条（对外优先、端口升序），可展开全部；「对外」徽标可当过滤器；
//   · 点击任意行复制 `host:port`（对外端口复制回环地址），复用全局 Toast。

struct PortOccupancySection: View {
    @ObservedObject private var inspector = PortInspector.shared
    @Stored private var consumer = UUID()
    @Stored private var showAll = false
    @Stored private var onlyExposed = false
    /// 减弱动态：刷新图标的无限旋转属于空间位移，直接停掉；但「停掉」不等于静止——
    /// 旋转在这里是「正在检测」的语义指示，静下来会被读成卡死/没反应。语义改由下面的
    /// 低频不透明度呼吸承载（同一根 isScanning 布尔驱动，不额外引入状态）。
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var filtered: [PortBinding] {
        onlyExposed ? inspector.bindings.filter(\.isExposed) : inspector.bindings
    }
    private var visible: [PortBinding] {
        showAll ? filtered : Array(filtered.prefix(6))
    }
    private var tcpCount: Int { inspector.bindings.filter { $0.proto == "TCP" }.count }
    private var udpCount: Int { inspector.bindings.filter { $0.proto == "UDP" }.count }
    private var exposedCount: Int { inspector.bindings.filter(\.isExposed).count }

    var body: some View {
        let visibleBindings = visible
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                MonitorSectionTitle("端口占用")
                    .frame(maxWidth: .infinity)
                refreshButton
            }

            summary

            if visibleBindings.isEmpty {
                emptyState
            } else {
                MonitorCard {
                    VStack(spacing: 0) {
                        ForEach(Array(visibleBindings.enumerated()), id: \.element.id) { index, item in
                            row(item)
                            if index < visibleBindings.count - 1 {
                                Rectangle()
                                    .fill(Color.primary.opacity(0.07))
                                    .frame(height: 0.5)
                            }
                        }
                    }
                }
            }

            footer
        }
        .onAppear { inspector.start(consumer: consumer) }
        .onDisappear { inspector.stop(consumer: consumer) }
    }

    // MARK: 摘要徽标

    private var summary: some View {
        HStack(spacing: 6) {
            chip("TCP \(tcpCount)", color: MonitorColors.download)
            chip("UDP \(udpCount)", color: MonitorColors.memory)
            chip("对外 \(exposedCount)", color: MonitorColors.upload, active: onlyExposed) {
                onlyExposed.toggle()
            }
            Spacer(minLength: 4)
            if inspector.isScanning {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.7)
                    .frame(width: 14, height: 14)
            }
        }
    }

    private func chip(_ text: String, color: Color, active: Bool = false, action: (() -> Void)? = nil) -> some View {
        let label = Text(text)
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                Capsule().fill(color.opacity(active ? 0.22 : 0.10))
            )
        return Group {
            if let action {
                Button(action: action) { label }
                    .buttonStyle(.plain)
                    .help(onlyExposed ? "显示全部端口" : "只看对局域网开放的端口")
            } else {
                label
            }
        }
    }

    // MARK: 行

    private func row(_ item: PortBinding) -> some View {
        Button {
            copy(item)
        } label: {
            HStack(spacing: 7) {
                // verbatim：避免整数被本地化成「59,615」而截断（5 位端口必须完整）
                Text(verbatim: "\(item.port)")
                    .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.primary)
                    .frame(width: 50, alignment: .leading)

                Text(item.proto)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(item.proto == "TCP" ? MonitorColors.download : MonitorColors.memory)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule().fill((item.proto == "TCP" ? MonitorColors.download : MonitorColors.memory).opacity(0.12))
                    )

                Text(item.process)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 4)

                Text(item.addressLabel)
                    .font(.system(size: 11, weight: .regular).monospaced())
                    .foregroundStyle(item.isExposed ? MonitorColors.upload : Color.secondary.opacity(0.75))
                    .lineLimit(1)
                    .layoutPriority(1)

                if item.isExposed {
                    Circle()
                        .fill(MonitorColors.upload)
                        .frame(width: 5, height: 5)
                        .help("对局域网开放")
                }
            }
            .frame(height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("进程 \(item.process)（pid \(item.pids.prefix(3).map(String.init).joined(separator: ", "))）\n点击复制 \(item.copyHost):\(item.port)")
    }

    // MARK: 空态 / 页脚

    private var emptyState: some View {
        HStack(spacing: 6) {
            Image(systemName: inspector.isScanning ? "hourglass" : "checkmark.shield")
                .font(.system(size: 11))
                .foregroundStyle(Theme.tertiaryText)
            Text(inspector.isScanning ? "检测中…" : (onlyExposed ? "没有对局域网开放的端口" : "未检测到监听端口"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(height: 36)
        .padding(.horizontal, 2)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            // v216：删掉「对外 = 同一局域网可访问」图例说明。
            Spacer(minLength: 4)
            if filtered.count > 6 {
                Button {
                    showAll.toggle()
                } label: {
                    Text(showAll ? "收起" : "全部 \(filtered.count)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(MonitorColors.download)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var refreshButton: some View {
        Button {
            inspector.scan(force: true)
        } label: {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                // 常态：整圈旋转（0.9s 线性，原地循环）。减弱动态：角度锁 0，不做任何位移。
                .rotationEffect(.degrees(inspector.isScanning && !reduceMotion ? 360 : 0))
                // 减弱动态的替代语义：alpha 在 1 ↔ 0.55 之间呼吸（单程 0.7s，全周期 1.4s）。
                // 不复用「位移」表达，也没有第二根状态：还是 isScanning 这一根布尔，只是
                // 循环动画从「角度 0→360」换成「alpha 1→0.55 并自动折返」。
                // 幅度不压到 0.3 以下（太淡会时隐时现像在闪）；周期刻意慢于旋转的 0.9s——
                // 快于 1s 会被读成「闪烁」，而不是「进行中」。
                .opacity(inspector.isScanning && reduceMotion ? 0.55 : 1)
                .animation(inspector.isScanning
                           ? (reduceMotion
                              ? .easeInOut(duration: 0.7).repeatForever(autoreverses: true)
                              : Theme.Motion.loop.repeatForever(autoreverses: false))
                           : .default,
                           value: inspector.isScanning)
        }
        .buttonStyle(.plain)
        .help("重新检测端口")
    }

    // MARK: 交互

    private func copy(_ item: PortBinding) {
        let text = "\(item.copyHost):\(item.port)"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        Toast.show("已复制 \(text)", icon: "doc.on.doc")
    }
}
