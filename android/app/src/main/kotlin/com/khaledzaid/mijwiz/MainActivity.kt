package com.khaledzaid.mijwiz

import com.ryanheise.audioservice.AudioServiceActivity

// AudioServiceActivity shares the Flutter engine with the playback service,
// which keeps music going in the background and in Android Auto.
class MainActivity : AudioServiceActivity()
