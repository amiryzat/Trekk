package com.amiryzat.trekk

import com.amiryzat.trekk.domain.CategoryRules
import com.amiryzat.trekk.domain.PaymentMethod
import com.amiryzat.trekk.ui.sharedIcons
import org.junit.Assert.assertTrue
import org.junit.Test

class SharedIconTest {
    @Test fun savedChoicesAndPaymentMethodsHaveSharedDrawables() {
        val names = CategoryRules.detailSymbols + PaymentMethod.entries.map { it.symbol }
        val missing = names.filterNot { it in sharedIcons }
        assertTrue("Missing shared drawables: $missing", missing.isEmpty())
    }
}
