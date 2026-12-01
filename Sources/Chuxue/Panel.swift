import SwiftUI

struct PanelActions {
    let shake: () -> Void
    let nextTrack: () -> Void
    let openAccessibility: () -> Void
    let quit: () -> Void
}

struct PanelView: View {
    @ObservedObject var s = Settings.shared
    let actions: PanelActions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                Text(L("初雪", "初雪", "Chuxue"))
                    .font(.system(size: 17, weight: .semibold))
                    .tracking(1)
                Text(s.snowing ? "\(s.amountName) · \(s.windName)" : L("雪停了", "雪停了", "Not snowing"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
                Spacer()
                Toggle("", isOn: $s.snowing)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
            }
            .padding(.bottom, 14)

            Group {
                IconSlider(value: $s.amount, range: 0...1, low: "snowflake", high: "cloud.snow.fill", help: L("雪量", "雪量", "Snowfall"))
                IconSlider(value: $s.wind, range: -1...1, low: "arrow.left", high: "arrow.right", help: L("风向和风力", "風向和風力", "Wind"), centerMark: true)
                    .padding(.top, 10)
            }
            .disabled(!s.snowing)

            Rule()

            VStack(spacing: 9) {
                ToggleRow(title: L("窗口积雪", "視窗積雪", "Snow on windows"), isOn: $s.windowSnow)
                ToggleRow(title: L("雪人", "雪人", "Snowmen"), isOn: $s.snowmen)
                ToggleRow(title: L("彩灯", "彩燈", "String lights"), isOn: $s.lights)
            }
            .disabled(!s.snowing)

            Rule()

            MusicRow(s: s, next: actions.nextTrack)

            Rule()

            VStack(alignment: .leading, spacing: 7) {
                Tip(key: "⌥", text: L("按住再点一下，朝那儿扔个雪球", "按住再點一下，朝那兒扔個雪球", "Hold, then click to throw a snowball"))
                Tip(symbol: "hand.point.up.left", text: L("拖动雪人，拎起来甩出去", "拖動雪人，拎起來甩出去", "Drag a snowman, then fling it"))
            }

            Button(action: actions.shake) {
                Label(L("抖落积雪", "抖落積雪", "Shake off the snow"), systemImage: "wind.snow")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .disabled(!s.snowing)
            .padding(.top, 12)

            if !s.axTrusted {
                Button(action: actions.openAccessibility) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "dock.rectangle")
                        Text(L("允许「辅助功能」读取 Dock 的准确宽度", "允許「輔助使用」讀取 Dock 的準確寬度", "Allow Accessibility to read the Dock’s exact width"))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .padding(.top, 10)
            }

            HStack {
                Toggle(L("登录时打开", "登入時開啟", "Open at login"), isOn: Binding(get: { s.launchAtLogin }, set: { s.launchAtLogin = $0 }))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L("退出", "結束", "Quit"), action: actions.quit)
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 14)
        .frame(width: 292)
    }
}

private struct Rule: View {
    var body: some View { Color.clear.frame(height: 22) }
}

private struct IconSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let low: String
    let high: String
    let help: String
    var centerMark = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: low)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Slider(value: $value, in: range)
                .controlSize(.small)
                .overlay(alignment: .center) {
                    if centerMark {
                        Capsule().fill(.secondary.opacity(0.5)).frame(width: 1.5, height: 9)
                            .allowsHitTesting(false)
                            .offset(y: 7)
                    }
                }
                .help(help)
            Image(systemName: high)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 16)
        }
    }
}

private struct ToggleRow: View {
    let title: String
    @Binding var isOn: Bool
    var body: some View {
        HStack {
            Text(title).font(.system(size: 13))
            Spacer()
            Toggle("", isOn: $isOn).toggleStyle(.switch).labelsHidden().controlSize(.mini)
        }
    }
}

private struct Tip: View {
    var key: String? = nil
    var symbol: String? = nil
    let text: String
    var body: some View {
        HStack(spacing: 7) {
            Group {
                if let key {
                    Text(key)
                        .font(.system(size: 11, weight: .medium))
                        .frame(width: 20, height: 17)
                        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.primary.opacity(0.07)))
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(.primary.opacity(0.16), lineWidth: 0.5))
                } else if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 17)
                }
            }
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }
}

private struct MusicRow: View {
    @ObservedObject var s: Settings
    let next: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button { s.music.toggle() } label: {
                    Image(systemName: s.music ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(.primary.opacity(0.08)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(s.music ? L("暂停", "暫停", "Pause") : L("播放", "播放", "Play"))
                VStack(alignment: .leading, spacing: 1) {
                    Text(L("八音盒", "八音盒", "Music box")).font(.system(size: 13))
                    Text(MusicBox.songs[s.track % MusicBox.songs.count].name)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: next) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help(L("下一首", "下一首", "Next"))
            }
            HStack(spacing: 10) {
                Image(systemName: "speaker.fill").font(.system(size: 9)).foregroundStyle(.secondary).frame(width: 16)
                Slider(value: $s.volume, in: 0...1).controlSize(.mini).help(L("音量", "音量", "Volume"))
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 9)).foregroundStyle(.secondary).frame(width: 16)
            }
            .opacity(s.music ? 1 : 0.55)
        }
    }
}
