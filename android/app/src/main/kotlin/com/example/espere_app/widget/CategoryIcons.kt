package com.example.espere_app.widget

import com.example.espere_app.R
import java.util.Locale

/** The icon of a category: by its icon name in the app, else by what its name says. */
object CategoryIcons {
    fun of(icon: String, name: String = ""): Int {
        val iconNorm = icon.lowercase(Locale.ROOT).trim()
        val resId = when (iconNorm) {
            // Food & Dining
            "restaurant", "fastfood" -> R.drawable.ic_cat_food
            "coffee", "local_cafe" -> R.drawable.ic_cat_coffee

            // Grocery & Daily Needs
            "shopping_bag", "local_grocery_store", "store" -> R.drawable.ic_cat_grocery

            // Transport & Travel
            "directions_car", "directions_bus", "drive_eta", "trip" -> R.drawable.ic_cat_transport
            "flight", "flight_takeoff", "airplane_ticket" -> R.drawable.ic_cat_flight
            "local_gas_station", "ev_station" -> R.drawable.ic_cat_fuel

            // Home & Housing
            "home", "house" -> R.drawable.ic_cat_home

            // Work & Career
            "work", "business_center" -> R.drawable.ic_cat_work

            // Education
            "school", "menu_book" -> R.drawable.ic_cat_school

            // Health & Fitness
            "fitness_center" -> R.drawable.ic_cat_fitness
            "local_hospital", "medical_services", "emergency", "healing" -> R.drawable.ic_cat_health

            // Shopping & Fashion
            "checkroom" -> R.drawable.ic_cat_shopping

            // Bills & Utilities
            "payments", "receipt_long", "receipt" -> R.drawable.ic_cat_bills
            "electric_bolt", "flash_on", "bolt" -> R.drawable.ic_cat_electric
            "water_drop", "opacity" -> R.drawable.ic_cat_water

            // Entertainment & Leisure
            "movie", "theaters" -> R.drawable.ic_cat_entertainment
            "sports_esports", "videogame_asset" -> R.drawable.ic_cat_gaming
            "sports_soccer", "sports" -> R.drawable.ic_cat_sports
            "celebration", "redeem", "card_giftcard", "cake" -> R.drawable.ic_cat_celebration
            "music_note", "queue_music" -> R.drawable.ic_cat_music

            // Pets & Family & Relationships
            "pets" -> R.drawable.ic_cat_pets
            "favorite", "volunteer_activism" -> R.drawable.ic_cat_favorite
            "groups", "group", "family_restroom", "child_care", "people" -> R.drawable.ic_cat_groups

            // Devices & Tech
            "devices", "computer", "laptop", "phone_android" -> R.drawable.ic_cat_devices

            // Savings & Investments
            "savings", "trending_up", "account_balance" -> R.drawable.ic_cat_savings

            // Others & Hobbies
            "build", "handyman" -> R.drawable.ic_cat_build
            "brush", "palette" -> R.drawable.ic_cat_brush
            "science" -> R.drawable.ic_cat_science
            "diamond" -> R.drawable.ic_cat_diamond

            else -> 0
        }

        if (resId != 0) return resId

        // Smart fallback based on category name if icon was generic or unrecognized
        val nameNorm = name.lowercase(Locale.ROOT).trim()
        return when {
            nameNorm.contains("coffee") || nameNorm.contains("cafe") || nameNorm.contains("tea") -> R.drawable.ic_cat_coffee
            nameNorm.contains("food") || nameNorm.contains("lunch") || nameNorm.contains("dinner") ||
                    nameNorm.contains("meal") || nameNorm.contains("snack") || nameNorm.contains("rest") -> R.drawable.ic_cat_food
            nameNorm.contains("grocer") || nameNorm.contains("mart") || nameNorm.contains("veg") -> R.drawable.ic_cat_grocery
            nameNorm.contains("flight") || nameNorm.contains("plane") || nameNorm.contains("travel") ||
                    nameNorm.contains("tour") || nameNorm.contains("trip") -> R.drawable.ic_cat_flight
            nameNorm.contains("fuel") || nameNorm.contains("petrol") || nameNorm.contains("diesel") || nameNorm.contains("gas") -> R.drawable.ic_cat_fuel
            nameNorm.contains("car") || nameNorm.contains("bus") || nameNorm.contains("train") ||
                    nameNorm.contains("cab") || nameNorm.contains("uber") || nameNorm.contains("ola") ||
                    nameNorm.contains("transport") || nameNorm.contains("metro") -> R.drawable.ic_cat_transport
            nameNorm.contains("home") || nameNorm.contains("rent") || nameNorm.contains("house") ||
                    nameNorm.contains("flat") || nameNorm.contains("room") || nameNorm.contains("apartment") -> R.drawable.ic_cat_home
            nameNorm.contains("work") || nameNorm.contains("office") || nameNorm.contains("job") ||
                    nameNorm.contains("business") || nameNorm.contains("salary") -> R.drawable.ic_cat_work
            nameNorm.contains("school") || nameNorm.contains("college") || nameNorm.contains("fee") ||
                    nameNorm.contains("book") || nameNorm.contains("study") || nameNorm.contains("edu") -> R.drawable.ic_cat_school
            nameNorm.contains("gym") || nameNorm.contains("fitness") || nameNorm.contains("workout") -> R.drawable.ic_cat_fitness
            nameNorm.contains("sport") || nameNorm.contains("football") || nameNorm.contains("cricket") -> R.drawable.ic_cat_sports
            nameNorm.contains("game") || nameNorm.contains("gaming") || nameNorm.contains("steam") -> R.drawable.ic_cat_gaming
            nameNorm.contains("pet") || nameNorm.contains("dog") || nameNorm.contains("cat") || nameNorm.contains("vet") -> R.drawable.ic_cat_pets
            nameNorm.contains("friend") || nameNorm.contains("group") || nameNorm.contains("family") -> R.drawable.ic_cat_groups
            nameNorm.contains("love") || nameNorm.contains("couple") || nameNorm.contains("partner") -> R.drawable.ic_cat_favorite
            nameNorm.contains("device") || nameNorm.contains("tech") || nameNorm.contains("electr") ||
                    nameNorm.contains("phone") || nameNorm.contains("laptop") || nameNorm.contains("gadget") -> R.drawable.ic_cat_devices
            nameNorm.contains("movie") || nameNorm.contains("cinema") || nameNorm.contains("netflix") ||
                    nameNorm.contains("ott") || nameNorm.contains("show") || nameNorm.contains("film") -> R.drawable.ic_cat_entertainment
            nameNorm.contains("party") || nameNorm.contains("celebrat") || nameNorm.contains("event") ||
                    nameNorm.contains("birthday") || nameNorm.contains("gift") -> R.drawable.ic_cat_celebration
            nameNorm.contains("bill") || nameNorm.contains("recharge") || nameNorm.contains("wifi") ||
                    nameNorm.contains("broadband") || nameNorm.contains("utility") -> R.drawable.ic_cat_bills
            nameNorm.contains("health") || nameNorm.contains("doctor") || nameNorm.contains("med") ||
                    nameNorm.contains("hospital") || nameNorm.contains("pharma") || nameNorm.contains("clinic") -> R.drawable.ic_cat_health
            nameNorm.contains("shop") || nameNorm.contains("cloth") || nameNorm.contains("dress") ||
                    nameNorm.contains("shoe") || nameNorm.contains("wear") || nameNorm.contains("fashion") -> R.drawable.ic_cat_shopping
            nameNorm.contains("save") || nameNorm.contains("invest") || nameNorm.contains("sip") ||
                    nameNorm.contains("mutual") || nameNorm.contains("stock") -> R.drawable.ic_cat_savings
            nameNorm.contains("repair") || nameNorm.contains("service") || nameNorm.contains("tool") -> R.drawable.ic_cat_build
            nameNorm.contains("water") -> R.drawable.ic_cat_water
            nameNorm.contains("power") || nameNorm.contains("current") -> R.drawable.ic_cat_electric
            nameNorm.contains("music") || nameNorm.contains("song") || nameNorm.contains("spotify") -> R.drawable.ic_cat_music
            nameNorm.contains("jewel") || nameNorm.contains("gold") || nameNorm.contains("diamond") -> R.drawable.ic_cat_diamond
            else -> R.drawable.ic_cat_other
        }
    }
}
