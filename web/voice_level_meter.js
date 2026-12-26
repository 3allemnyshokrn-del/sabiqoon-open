(function () {
  let stream = null;
  let audioContext = null;
  let source = null;
  let analyser = null;
  let intervalId = null;

  async function stop() {
    if (intervalId !== null) {
      window.clearInterval(intervalId);
      intervalId = null;
    }

    if (stream !== null) {
      for (const track of stream.getTracks()) {
        try {
          track.stop();
        } catch (_) {}
      }
      stream = null;
    }

    if (source !== null) {
      try {
        source.disconnect();
      } catch (_) {}
      source = null;
    }

    if (analyser !== null) {
      try {
        analyser.disconnect();
      } catch (_) {}
      analyser = null;
    }

    if (audioContext !== null) {
      const context = audioContext;
      audioContext = null;
      try {
        if (context.state !== 'closed') {
          await context.close();
        }
      } catch (_) {}
    }
  }

  async function start(onLevel) {
    if (intervalId !== null || stream !== null || audioContext !== null) {
      await stop();
    }

    if (typeof onLevel !== 'function') {
      throw new Error('A level callback is required.');
    }

    const AudioContextConstructor = window.AudioContext || window.webkitAudioContext;
    if (!AudioContextConstructor) {
      throw new Error('Web Audio is not supported by this browser.');
    }

    if (
      !navigator.mediaDevices ||
      typeof navigator.mediaDevices.getUserMedia !== 'function'
    ) {
      throw new Error('Microphone access is not supported by this browser.');
    }

    try {
      audioContext = new AudioContextConstructor();
      const resumeResult = audioContext.resume().then(
        () => true,
        () => false,
      );
      stream = await navigator.mediaDevices.getUserMedia({ audio: true });
      if (!(await resumeResult) && audioContext.state !== 'running') {
        await audioContext.resume();
      }
      source = audioContext.createMediaStreamSource(stream);
      analyser = audioContext.createAnalyser();
      analyser.fftSize = 2048;
      source.connect(analyser);

      const samples = new Float32Array(analyser.fftSize);
      let failedCallbacks = 0;
      intervalId = window.setInterval(() => {
        if (analyser === null || typeof onLevel !== 'function') {
          return;
        }

        analyser.getFloatTimeDomainData(samples);
        let sumSquares = 0;
        for (const sample of samples) {
          sumSquares += sample * sample;
        }
        const rms = Math.min(1, Math.max(0, Math.sqrt(sumSquares / samples.length)));
        try {
          onLevel(rms);
          failedCallbacks = 0;
        } catch (_) {
          // A callback that keeps failing must not keep the microphone and this
          // timer running in the background, so stop after a few failures.
          failedCallbacks += 1;
          if (failedCallbacks >= 5) {
            stop();
          }
        }
      }, 1000 / 30);

      return true;
    } catch (error) {
      await stop();
      const errorName = error && typeof error === 'object' ? error.name : '';
      if (
        errorName === 'NotAllowedError' ||
        errorName === 'PermissionDeniedError' ||
        errorName === 'SecurityError'
      ) {
        throw new Error('Microphone permission was denied.');
      }
      const message = error && error.message ? error.message : 'Unable to start microphone level meter.';
      throw new Error(message);
    }
  }

  window.sabiqoonLevelMeter = { start, stop };
})();
