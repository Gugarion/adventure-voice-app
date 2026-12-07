package com.adventurevoice.spike

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

/** The Compose screen is driven by the shared Swift rules: options read by Swift, votes counted by Swift. */
@RunWith(AndroidJUnit4::class)
class BridgeTest {
    @get:Rule val rule = createAndroidComposeRule<MainActivity>()

    @Test fun swiftReadsTheOptionsAndCountsTheVotes() {
        rule.onNodeWithTag("engine").assertTextEquals("Rules by: Swift on Android")
        // "**B)** Hide in the crates." in the DM's text: Swift's option reader strips the markdown.
        rule.onNodeWithTag("option-B").assertTextContains("B) Hide in the crates.", substring = true)
        rule.onNodeWithTag("waiting").assertTextContains("Kit, Sam, Ana", substring = true)
        rule.onNodeWithTag("option-A").performClick()   // Kit
        rule.onNodeWithTag("option-B").performClick()   // Sam
        rule.onNodeWithTag("waiting").assertTextContains("Waiting on: Ana", substring = true)
        rule.onNodeWithTag("option-B").performClick()   // Ana
        rule.onNodeWithTag("winner").assertIsDisplayed().assertTextEquals("Winner: B")
    }
}
