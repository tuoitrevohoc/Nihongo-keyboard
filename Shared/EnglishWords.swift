import Foundation

/// English words and letter abbreviations written as they are in everyday
/// Japanese (PDFで送って, iPhoneを買った, OKです): typing pdf offers PDF on the bar.
enum EnglishWords {
    /// The word as it is written, for the letters typed (lowercase, no apostrophes).
    static func word(for raw: String) -> String? { table[raw] }

    /// Keyed by the letters that spell it: wifi gives Wi-Fi's entry, tshirt T-shirt.
    private static let table: [String: String] = {
        var table: [String: String] = [:]
        for word in words {
            let key = String(word.lowercased().filter(\.isLetter))
            if key.count >= 2, table[key] == nil { table[key] = word }
        }
        return table
    }()

    /// The usual spelling of each; the first of two with the same letters wins.
    private static let words = [
        // Office and study
        "PDF", "PPT", "Word", "Excel", "PowerPoint", "Email", "OK", "NG", "Hi", "Hello", "Bye", "Byebye",
        "Sorry", "Yes", "Thanks", "Thank you", "Please",
        "KPI", "CEO", "CFO", "CTO", "HR", "PM", "PR", "AI", "IT", "VIP", "PS", "OL", "OB", "OG",
        "MBA", "PhD", "GPA", "IELTS", "TOEIC", "TOEFL", "JLPT", "EJU",
        "DIY", "FYI", "ASAP", "deadline", "meeting", "project", "idea", "team",
        "bug", "debug", "demo", "online", "offline", "level", "cool", "nice",
        "OMG", "LOL", "vlog", "blog",
        // Tech and phones
        "App", "iPhone", "iPad", "iOS", "Mac", "MacBook", "AirPods", "Android", "Windows",
        "WiFi", "USB", "Type-C", "SIM", "GPS", "Bluetooth", "PC", "SNS",
        "CPU", "GPU", "SSD", "HDMI", "LED", "VR", "AR", "IP", "ID",
        "LINE", "Google", "YouTube", "Instagram", "TikTok", "Facebook", "Twitter", "Netflix", "Amazon",
        "ChatGPT", "GPT", "Claude", "Apple", "Microsoft", "Sony", "Nintendo", "Switch", "PlayStation",
        "UI", "UX", "API", "SDK", "URL", "HTML", "CSS", "JS", "Python", "Java", "Swift",
        "Linux", "GitHub", "Git", "logo", "PNG", "JPG", "GIF", "DVD", "CD", "TV", "Zoom", "Slack", "Office",
        // Daily life
        "JR", "NHK", "ATM", "IC", "Suica", "PASMO", "PayPay", "DNA", "SUV", "NBA", "FIFA", "MV", "DJ", "T-shirt",
        "Starbucks", "KFC", "McDonald's", "Uniqlo", "Muji", "Lawson", "FamilyMart", "7-Eleven",
        "Uber", "Airbnb", "Visa", "MasterCard", "JCB", "PayPal", "Kindle",
        "Nike", "Adidas", "Zara", "IKEA", "Costco", "Toyota", "Honda",
        "SPA", "yoga", "gym", "XL", "XXL", "XS",
        "Mr", "Mrs", "Ms", "Dr",
        // Units
        "AM", "GB", "MB", "KB", "TB", "km", "kg", "cm", "mm", "ml", "Hz",
    ]
}
