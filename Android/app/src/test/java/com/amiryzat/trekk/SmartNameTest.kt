package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** Made-up people. The shops are public brands and their registered companies. The same cases as SmartNameTests.swift. */
class SmartNameTest {
    @Test fun people() {
        expect(mapOf(
            "MOHAMAD HARIZ DANIAL BIN KAMARUL" to "Hariz Danial", "PUTERI SOFEA ALYA BINTI HAMDAN" to "Puteri Sofea Alya", "LIM JIA HAO" to "Lim Jia Hao",
            "NG WEI HONG" to "Ng Wei Hong", "KUMAR A/L RAMASAMY" to "Kumar", "PRIYA D/O MANIAM" to "Priya", "DEVI A P SAMY" to "Devi", "LEE ANAK JUGAH" to "Lee",
            "SITI NUR AISYAH BT RAZAK" to "Siti Nur Aisyah", "ABDUL RAHMAN BIN OSMAN" to "Abdul Rahman", "SYED AHMAD FAIZ BIN SYED OMAR" to "Syed Ahmad Faiz",
            "Muhd. Irfan Hakim B. Zaki" to "Irfan Hakim", "MUHAMMAD HARIZ DANIAL BIN" to "Hariz Danial",
            // Only one name would be left.
            "MUHAMMAD ALI" to "Muhammad Ali", "MOHD FARID BIN SALLEH" to "Mohd Farid",
        ))
    }

    @Test fun shops() {
        expect(mapOf(
            "7E-MALAYSIAN SDN BHD" to "7E", "7-ELEVEN MALAYSIA SDN BHD" to "7E", "GERBANG ALAF RESTAURANTS SDN BHD" to "McDonald's", "99 SPEED MART SDN BHD" to "99 Speedmart",
            "KFC TAPAH" to "KFC Tapah", "TOUCH N GO" to "Touch 'n Go", "MR DIY" to "MR.DIY", "MR DIY (M) SDN BHD - TAPAH" to "MR.DIY Tapah", "AEON CO. (M) BHD" to "AEON",
            "AEON BIG (M) SDN BHD" to "AEON BiG", "WATSON'S PERSONAL CARE STORES SDN BHD" to "Watsons", "KK SUPERMART & SUPERSTORE SDN BHD" to "KK Mart",
            "SUBWAY LUMUT" to "Subway Lumut", "MAD HAIR STUDIO" to "Mad Hair Studio", "KEDAI KOPI MAJU SDN BHD TAPAH" to "Kedai Kopi Maju Tapah", "ABC (M) SDN BHD" to "ABC",
            "PAYPAL *SPOTIFY" to "Spotify", "SHELL 123456 IPOH" to "Shell Ipoh", "SS2 BAKERY" to "SS2 Bakery", "UNIVERSITI UITM PERAK" to "Universiti UITM Perak",
            "  petronas   KM 12  " to "PETRONAS KM 12", "restoran al-amin" to "Restoran Al-Amin", "O'BRIENS CAFE" to "O'Briens Cafe", "陈伟强" to "陈伟强", "KEDAI ☕️ SDN BHD" to "Kedai ☕️", "12345678" to "12345678", "" to "",
        ))
    }

    // Looks like a person or a brand and isn't one, or can't be told.
    @Test fun doubtfulNamesAreOnlyTidied() {
        expect(mapOf(
            "MOHAMAD NASI KANDAR" to "Mohamad Nasi Kandar", "MOHAMED YUSOF ENTERPRISE" to "Mohamed Yusof Enterprise", "NG KIM HUAT TRADING" to "Ng Kim Huat Trading",
            "TAMAN BT CAVES" to "Taman Bt Caves", "RECYCLE BIN SDN BHD" to "Recycle Bin", "KEDAI ANAK MAMI" to "Kedai Anak Mami", "GRAB A BITE CAFE" to "Grab A Bite Cafe",
            // One company behind two brands.
            "QSR STORES SDN BHD" to "QSR Stores", "APPLE ORCHARD CAFE" to "Apple Orchard Cafe", "Grabbers Test" to "Grabbers Test",
        ))
    }

    @Test fun aCompanyGetsItsBrandsCategory() {
        assertTrue(CategoryRules.categoryName("GERBANG ALAF RESTAURANTS SDN BHD") == CategoryRules.categoryName("McDonald's"))
        assertTrue(CategoryRules.categoryName("McDonald's") == "Food")
        assertTrue(CategoryRules.categoryName("QSR STORES SDN BHD") == null)
    }

    private fun expect(examples: Map<String, String>) {
        for ((detected, name) in examples) assertEquals(detected, name, SmartName.display(detected))
    }

    @Test fun whichTextsAreOneMerchant() {
        fun same(a: String, b: String) = LearnedName.id(a) == LearnedName.id(b)
        assertTrue(same("7E-MALAYSIAN SDN BHD", "7-ELEVEN MALAYSIA SDN BHD"))
        assertTrue(same("SHELL 123456 IPOH", "Shell 654321 Ipoh"))
        assertTrue(same("DEVI A/P SAMY", "DEVI A P SAMY"))
        assertTrue(same("MOHAMAD HARIZ DANIAL BIN KAMARUL", "MUHD HARIZ DANIAL B KAMARUL"))
        assertTrue(!same("HARIZ DANIAL BIN KAMARUL", "HARIZ DANIAL BIN OSMAN"))
        assertTrue(!same("KFC TAPAH", "KFC IPOH"))
        assertTrue(!same("MAJU SDN BHD", "MAJU PLT"))
        assertTrue(!same("MAD HAIR STUDIO", "MAD HAIR"))
        // The same record on both phones: the iPhone's test has this id too.
        assertTrue(LearnedName.id("KEDAI SYNTHETIC SDN BHD") == "0a351161-0394-8575-994b-4d5cd3c51c89")
        assertTrue(same("KEDAI SYNTHETIC SDN.BHD.", "KEDAI SYNTHETIC SDN BHD"))
    }
}
