import SwiftUI

enum AppTab: String, CaseIterable, Hashable {
    case home, saved, pantry, profile
    // history is now a sub-view of ProfileView (see ProfileView.swift)

    var title: String {
        switch self {
        case .home:    return "Home"
        case .saved:   return "Favorites"
        case .pantry:  return "Pantry"
        case .profile: return "Profile"
        }
    }
    var systemImage: String {
        switch self {
        case .home:    return "house"
        case .saved:   return "heart"
        case .pantry:  return "refrigerator"
        case .profile: return "person.crop.circle"
        }
    }
    var systemImageFilled: String {
        switch self {
        case .home:    return "house.fill"
        case .saved:   return "heart.fill"
        case .pantry:  return "refrigerator"
        case .profile: return "person.crop.circle.fill"
        }
    }
}

