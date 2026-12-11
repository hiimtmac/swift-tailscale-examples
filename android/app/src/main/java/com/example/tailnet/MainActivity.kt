package com.example.tailnet

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle

class MainActivity : ComponentActivity() {
    private val model: DemoViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            MaterialTheme {
                LaunchedEffect(model) {
                    lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) { model.foreground() }
                }
                Surface(modifier = Modifier.fillMaxSize()) { DemoScreen(model) }
            }
        }
    }
}

@Composable
private fun DemoScreen(model: DemoViewModel) {
    val state by model.state.collectAsStateWithLifecycle()
    // Auth keys intentionally do not use rememberSaveable, which persists UI state.
    var key by remember { mutableStateOf(model.initialKey()) }
    var servers by remember { mutableStateOf(model.initialServers()) }
    LaunchedEffect(state.connected) { if (state.connected) key = "" }
    Column(
        modifier = Modifier.windowInsetsPadding(WindowInsets.safeDrawing)
            .padding(24.dp).verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text("Tailnet Demo", style = MaterialTheme.typography.headlineLarge)
        Text("Swift networking · Kotlin + Compose", style = MaterialTheme.typography.bodyMedium)
        Text("Connection", style = MaterialTheme.typography.titleMedium)
        Text(state.connection)
        if (state.cleanupStatus.isNotEmpty()) Text(state.cleanupStatus)
        if (!state.connected) {
            OutlinedTextField(
                value = key,
                onValueChange = { key = it },
                label = { Text("Auth key (first enrollment only)") },
                visualTransformation = PasswordVisualTransformation(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                singleLine = true,
                modifier = Modifier.fillMaxWidth(),
            )
            OutlinedTextField(
                value = servers,
                onValueChange = { servers = it },
                label = { Text("HTTPS server URLs, one per line") },
                minLines = 2,
                modifier = Modifier.fillMaxWidth(),
            )
            Button(onClick = { model.connect(key, servers); key = "" }, enabled = !state.connecting) { Text("Connect / Enroll") }
        }
        Text("Server", style = MaterialTheme.typography.titleMedium)
        state.servers.forEach { server ->
            androidx.compose.foundation.layout.Row {
                RadioButton(
                    selected = state.selected == server,
                    onClick = { model.select(server) },
                    enabled = !state.requesting,
                )
                Text(server.host, modifier = Modifier.padding(top = 12.dp))
            }
        }
        Text(state.serverStatus)
        state.count?.let { Text("Shared counter: $it", style = MaterialTheme.typography.headlineSmall) }
        Button(onClick = model::increment, enabled = state.connected && !state.requesting) {
            Text("Increment Counter")
        }
        if (state.requesting || state.connecting) CircularProgressIndicator()
        if (state.path.isNotEmpty()) Text(state.path, style = MaterialTheme.typography.bodySmall)
        TextButton(onClick = model::disconnect) { Text("Disconnect") }
        Spacer(Modifier.height(12.dp))
        Text("Only this app uses the embedded tailnet node. The node stops while the app is in the background.")
    }
}
