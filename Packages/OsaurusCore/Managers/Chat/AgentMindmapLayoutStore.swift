//
//  AgentMindmapLayoutStore.swift
//  osaurus
//
//  Remembers where the person dragged agents on the Agent Mindmap, across
//  windows and launches. Empty until the first drag, so an untouched map
//  keeps arranging itself as agents come and go.
//

import Combine
import CoreGraphics
import Foundation

@MainActor
final class AgentMindmapLayoutStore: ObservableObject {
    static let shared = AgentMindmapLayoutStore()
    static let defaultsKey = "agentMindmapLayout.v1"

    private struct Stored: Codable {
        var x: Double
        var y: Double
    }

    /// Positions by `AgentMindmapModel.key(for:)`.
    @Published private(set) var positions: [String: CGPoint]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored =
            defaults.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode([String: Stored].self, from: $0) } ?? [:]
        positions = stored.mapValues { AgentMindmapLayout.clamp(CGPoint(x: $0.x, y: $0.y)) }
    }

    var isCustomized: Bool { !positions.isEmpty }

    /// Puts `key` at `point`. Every other agent in `shown` stays where it
    /// is now, so the arrangement the person made holds when agents are
    /// added later.
    func move(_ key: String, to point: CGPoint, keeping shown: [String: CGPoint]) {
        var next = positions
        for (other, place) in shown where next[other] == nil {
            next[other] = AgentMindmapLayout.clamp(place)
        }
        next[key] = AgentMindmapLayout.clamp(point)
        positions = next
        let stored = next.mapValues { Stored(x: Double($0.x), y: Double($0.y)) }
        if let data = try? JSONEncoder().encode(stored) { defaults.set(data, forKey: Self.defaultsKey) }
    }

    /// Back to the circle.
    func reset() {
        positions = [:]
        defaults.removeObject(forKey: Self.defaultsKey)
    }
}

/// The Agent Mindmap's background scenes.
enum AgentMindmapBackground: String, CaseIterable, Identifiable {
    case none, extinction, flowers, matrix, snow, reef, stars

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: L("No Background")
        case .extinction: L("Dinosaur Extinction")
        case .flowers: L("Flower Field")
        case .matrix: L("Matrix")
        case .snow: L("Snow with Santa")
        case .reef: L("Underwater Reef")
        case .stars: L("Starry Sky")
        }
    }

    /// The scenes a person can turn on, in the header's order.
    static let scenes = allCases.filter { $0 != .none }

    /// The SF Symbol on the scene's header button.
    var symbol: String {
        switch self {
        case .none: "photo"
        case .extinction: "flame"
        case .flowers: "camera.macro"
        case .matrix: "chevron.left.forwardslash.chevron.right"
        case .snow: "snowflake"
        case .reef: "fish"
        case .stars: "moon.stars"
        }
    }
}

/// Remembers the chosen background across windows and launches.
@MainActor
final class AgentMindmapBackgroundStore: ObservableObject {
    static let shared = AgentMindmapBackgroundStore()
    static let defaultsKey = "agentMindmapBackground.v1"

    @Published private(set) var background: AgentMindmapBackground
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        background = defaults.string(forKey: Self.defaultsKey).flatMap(AgentMindmapBackground.init(rawValue:)) ?? .none
    }

    /// A scene's button: turns the scene on, or off when it is already on.
    func toggle(_ scene: AgentMindmapBackground) {
        choose(background == scene ? .none : scene)
    }

    func choose(_ background: AgentMindmapBackground) {
        self.background = background
        if background == .none {
            defaults.removeObject(forKey: Self.defaultsKey)
        } else {
            defaults.set(background.rawValue, forKey: Self.defaultsKey)
        }
    }
}
