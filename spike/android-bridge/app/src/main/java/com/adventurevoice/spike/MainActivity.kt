package com.adventurevoice.spike

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import org.json.JSONObject

/** A DM turn as the DM writes it. Swift finds the options in it. */
const val TURN = "The hatch groans open on the dark hold.\n\nA) Run for the lift\n**B)** Hide in the crates.\n- C) Fight"
val NAMES = listOf("Kit", "Sam", "Ana")

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val first = Bridge.send(JSONObject().put("type", "start").put("text", TURN).toString())
        setContent { MaterialTheme { Surface { Table(first) } } }
    }
}

@androidx.compose.runtime.Composable
fun Table(first: String) {
    var state by remember { mutableStateOf(JSONObject(first)) }
    var voter by remember { mutableIntStateOf(0) }
    val options = state.optJSONArray("options")
    val waiting = state.optJSONArray("waiting")
    Column(Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("Rules by: " + state.optString("engine"), Modifier.testTag("engine"), style = MaterialTheme.typography.titleMedium)
        Text(TURN.substringBefore("\n"))
        for (i in 0 until (options?.length() ?: 0)) {
            val o = options!!.getJSONObject(i)
            val letter = o.getString("letter")
            Button(
                onClick = {
                    val intent = JSONObject().put("type", "vote").put("voter", voter % NAMES.size).put("letter", letter)
                    state = JSONObject(Bridge.send(intent.toString()))
                    voter += 1
                },
                modifier = Modifier.fillMaxWidth().testTag("option-$letter"),
            ) { Text("$letter) ${o.getString("text")}  ·  ${o.getInt("votes")}") }
        }
        if (state.optBoolean("complete")) {
            Text("Winner: " + state.optString("winner"), Modifier.testTag("winner"), style = MaterialTheme.typography.headlineSmall)
        } else {
            val names = (0 until (waiting?.length() ?: 0)).joinToString(", ") { waiting!!.getString(it) }
            Text("Next to vote: ${NAMES[voter % NAMES.size]}. Waiting on: $names", Modifier.testTag("waiting"))
        }
    }
}
