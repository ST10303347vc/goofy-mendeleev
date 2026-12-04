(() => {
    const base = '/api/health/set-voice';
    const maxBytes = 4 * 1024 * 1024;
    const sampleRate = 16000;
    const maxSeconds = 30;

    async function encodeWav(recording) {
        const decoder = new AudioContext({ sampleRate });
        let samples;
        try {
            const audio = await decoder.decodeAudioData(await recording.arrayBuffer());
            if (audio.sampleRate !== sampleRate || audio.length > maxSeconds * sampleRate)
                throw new Error('Record a set note up to 30 seconds long.');
            samples = audio.getChannelData(0);
        } finally {
            await decoder.close();
        }
        const wav = new DataView(new ArrayBuffer(44 + samples.length * 2));
        const writeText = (offset, value) => {
            for (let i = 0; i < value.length; i++) wav.setUint8(offset + i, value.charCodeAt(i));
        };
        writeText(0, 'RIFF');
        wav.setUint32(4, wav.byteLength - 8, true);
        writeText(8, 'WAVEfmt ');
        wav.setUint32(16, 16, true);
        wav.setUint16(20, 1, true);
        wav.setUint16(22, 1, true);
        wav.setUint32(24, sampleRate, true);
        wav.setUint32(28, sampleRate * 2, true);
        wav.setUint16(32, 2, true);
        wav.setUint16(34, 16, true);
        writeText(36, 'data');
        wav.setUint32(40, samples.length * 2, true);
        for (let i = 0; i < samples.length; i++) {
            const sample = Math.max(-1, Math.min(1, samples[i]));
            wav.setInt16(44 + i * 2, sample < 0 ? sample * 32768 : sample * 32767, true);
        }
        return new Blob([wav.buffer], { type: 'audio/wav' });
    }
    const fields = [
        { id: 'reps', label: 'Reps', min: 1, max: 9999 },
        { id: 'seconds', label: 'Hold (seconds)', min: 1, max: 3600 },
        { id: 'load_kg', label: 'External load (kg)', min: 0, max: 1000, step: 'any' },
        { id: 'rir', label: 'Reps in reserve', min: 0, max: 20 },
        { id: 'load_convention', label: 'Load measured as', options: {
            dumbbell_per_hand: 'Dumbbell per hand', barbell_total: 'Barbell total',
            single_implement: 'One implement', bodyweight: 'Bodyweight'
        } },
        { id: 'set_class', label: 'Set class', options: {
            'warm-up': 'Warm-up', working: 'Working', practice: 'Practice', power: 'Power'
        } },
        { id: 'assistance', label: 'Assistance', limit: 160 },
        { id: 'variation', label: 'Variation', limit: 160 },
        { id: 'symptom_note', label: 'Symptom note', limit: 500 },
    ];

    window.SetVoiceEntry = {
        props: { disabled: Boolean, keyOnly: Boolean, exerciseId: String },
        emits: ['apply', 'locked'],
        data() {
            return {
                open: false, configured: false, editKey: false, keyText: '', error: '', status: '',
                pending: '', recording: false, stream: null, recorder: null, clip: null, clipUrl: '',
                preview: null, controller: null, generation: 0, fields,
            };
        },
        computed: {
            reviewFields() { return fields.filter(f => Object.hasOwn(this.preview?.draft || {}, f.id)); },
            available() { return Boolean(window.isSecureContext && navigator.mediaDevices?.getUserMedia && window.MediaRecorder); },
        },
        watch: { disabled(value) { if (value) this.close(); } },
        beforeUnmount() { this.close(); },
        methods: {
            stopTracks() {
                for (const track of this.stream?.getTracks() || []) track.stop();
                this.stream = null;
            },
            discardClip() {
                this.clip = null;
                if (this.clipUrl) URL.revokeObjectURL(this.clipUrl);
                this.clipUrl = '';
            },
            close() {
                this.generation++;
                this.controller?.abort();
                if (this.recorder?.state === 'recording') this.recorder.stop();
                this.recorder = null;
                this.stopTracks();
                this.discardClip();
                this.open = false;
                this.pending = '';
                this.keyText = '';
                this.editKey = false;
                this.recording = false;
                this.preview = null;
                this.error = '';
            },
            async call(path, options, useResult) {
                if (this.pending) return;
                const generation = this.generation;
                this.pending = path.startsWith('/preview') ? 'DeepSeek is reading your clip…' : 'Reading key settings…';
                this.error = '';
                this.controller = new AbortController();
                try {
                    const response = await fetch(base + path, {
                        cache: 'no-store', ...options, signal: this.controller.signal,
                        headers: { ...options.headers, 'X-Goofy-Voice': '1' },
                    });
                    const result = await response.json().catch(() => ({}));
                    if (generation !== this.generation) return;
                    if (response.status === 423) { this.close(); this.$emit('locked'); return; }
                    if (!response.ok) throw new Error(result.error || 'The request could not be completed.');
                    useResult(result);
                } catch (error) {
                    if (generation === this.generation && error.name !== 'AbortError') this.error = error.message;
                } finally {
                    if (generation === this.generation) { this.pending = ''; this.controller = null; }
                }
            },
            async toggle() {
                if (this.open) { this.close(); return; }
                this.open = true;
                this.status = '';
                await this.call('/key', {}, data => { this.configured = data.configured; this.editKey = this.keyOnly || !data.configured; });
            },
            saveKey(remove = false) {
                const options = remove ? { method: 'DELETE' } : {
                    method: 'PUT', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ key: this.keyText.trim() }),
                };
                this.keyText = '';
                return this.call('/key', options, result => {
                    this.configured = result.configured;
                    this.editKey = this.keyOnly || !result.configured;
                    this.status = result.configured ? 'API key saved on this device.' : 'API key removed.';
                });
            },
            async record() {
                if (this.disabled || this.pending || this.recording || !this.configured) return;
                const generation = this.generation;
                this.error = ''; this.status = ''; this.preview = null;
                this.discardClip();
                this.pending = 'Requesting microphone…';
                try {
                    const stream = await navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1 }, video: false });
                    if (generation !== this.generation) { stream.getTracks().forEach(track => track.stop()); return; }
                    this.stream = stream;
                    const type = ['audio/webm;codecs=opus', 'audio/webm', 'audio/ogg;codecs=opus', 'audio/mp4']
                        .find(mime => MediaRecorder.isTypeSupported(mime));
                    if (!type) throw new Error('This browser cannot record a supported audio format.');
                    const recorder = new MediaRecorder(stream, { mimeType: type, audioBitsPerSecond: 32000 });
                    const chunks = [];
                    let bytes = 0;
                    this.recorder = recorder;
                    recorder.ondataavailable = event => {
                        if (generation !== this.generation) return;
                        bytes += event.data.size;
                        if (bytes <= maxBytes) chunks.push(event.data);
                        else if (recorder.state === 'recording') recorder.stop();
                    };
                    recorder.onerror = () => { if (generation === this.generation) {
                        this.close(); this.status = 'Recording failed. Open voice entry to try again.';
                    } };
                    recorder.onstop = async () => {
                        if (generation !== this.generation) return;
                        this.stopTracks();
                        this.recording = false; this.recorder = null;
                        if (!bytes || bytes > maxBytes) { this.error = 'Record a shorter, audible set note (up to 4 MB).'; return; }
                        this.pending = 'Preparing clip…';
                        try {
                            const clip = await encodeWav(new Blob(chunks, { type }));
                            if (generation !== this.generation) return;
                            this.clip = clip;
                            this.clipUrl = URL.createObjectURL(clip);
                        } catch (error) {
                            if (generation === this.generation) this.error = error.message || 'Could not read this recording.';
                        } finally {
                            if (generation === this.generation) this.pending = '';
                        }
                    };
                    recorder.start(1000);
                    this.recording = true;
                } catch (e) {
                    if (generation === this.generation) {
                        this.stopTracks();
                        this.error = e.name === 'NotAllowedError' ? 'Microphone access was declined. Allow it in your desktop browser or enter the set by hand.' : e.message;
                    }
                } finally { if (generation === this.generation) this.pending = ''; }
            },
            stop() { if (this.recorder?.state === 'recording') this.recorder.stop(); },
            send() {
                if (!this.clip) return;
                return this.call('/preview?exercise=' + encodeURIComponent(this.exerciseId), { method: 'POST', headers: { 'Content-Type': 'audio/wav' }, body: this.clip }, result => {
                    this.discardClip();
                    this.preview = result;
                });
            },
            apply() {
                if (!this.preview || this.disabled || !['same', 'unspecified'].includes(this.preview.exercise?.match)) return;
                const patch = {};
                for (const field of this.reviewFields) {
                    const value = this.preview.draft[field.id];
                    if (value === '' || value == null) continue;
                    if (field.min != null) {
                        const n = Number(value);
                        if (!Number.isFinite(n) || n < field.min || n > field.max || (!field.step && !Number.isInteger(n))) {
                            this.error = 'Check the value for ' + field.label.toLowerCase() + '.';
                            return;
                        }
                        patch[field.id] = n;
                    } else {
                        patch[field.id] = String(value).trim();
                    }
                }
                if (!Object.keys(patch).length) { this.error = 'Keep at least one value, or discard the preview.'; return; }
                if (patch.load_convention === 'bodyweight' && patch.load_kg > 0) {
                    this.error = 'Choose how the external load was measured, or remove it for bodyweight.'; return;
                }
                this.$emit('apply', patch);
                this.close();
                this.status = 'Voice values added to this set draft.';
            },
        },
        template: `
        <section class="set-voice" :aria-label="keyOnly ? 'DeepSeek voice logging settings' : 'Voice set entry'">
            <button type="button" class="set-voice__toggle" :aria-expanded="open" :disabled="disabled" @click="toggle">
                <i class="ph-light ph-microphone" aria-hidden="true"></i> {{ keyOnly ? 'DeepSeek voice logging' : open ? 'Close voice entry' : 'Dictate this set' }}
            </button>
            <div v-if="open" class="set-voice__panel">
                <p>{{ keyOnly ? 'Use your DeepSeek API key to dictate sets during guided lifts.' : 'Record up to 30 seconds. When you send the clip, DeepSeek transcribes it and reads it alongside the current exercise name.' }}</p>
                <div v-if="editKey" class="set-voice__key">
                    <label>{{ configured ? 'Replace DeepSeek API key' : 'DeepSeek API key' }} <input type="password" autocomplete="off" maxlength="253" spellcheck="false" v-model="keyText" @keydown.enter.prevent="keyText.trim() && saveKey()"></label>
                    <small>Stored in this device’s credential manager.</small>
                    <button type="button" :disabled="!!pending || !keyText.trim()" @click="saveKey()">Save key</button>
                    <button v-if="configured" type="button" :disabled="!!pending" @click="saveKey(true)">Remove key</button>
                </div>
                <template v-if="configured && !keyOnly">
                    <button v-if="!recording && !pending && !preview && !clip" type="button" @click="editKey = !editKey">{{ editKey ? 'Hide key settings' : 'Manage key' }}</button>
                    <p v-if="!available">Microphone recording is unavailable in this browser. Manual set entry is available.</p>
                    <button v-else-if="!recording && !preview && !clip" type="button" class="set-voice__primary" :disabled="!!pending" @click="record">Record set note</button>
                    <button v-if="recording" type="button" class="set-voice__recording" @click="stop">● Recording · Stop</button>
                    <div v-if="clip" class="set-voice__clip">
                        <audio :src="clipUrl" controls aria-label="Review recorded set note"></audio>
                        <button type="button" class="set-voice__primary" :disabled="!!pending" @click="send">Send clip to DeepSeek</button>
                        <button type="button" :disabled="!!pending" @click="discardClip">Discard clip</button>
                    </div>
                    <div v-if="preview" class="set-voice__review">
                        <blockquote v-if="preview.transcript">{{ preview.transcript }}</blockquote>
                        <p v-if="!['same', 'unspecified'].includes(preview.exercise?.match)" class="set-voice__error">This card is {{ preview.exercise?.expected }}. {{ preview.exercise?.spoken ? 'Heard “' + preview.exercise.spoken + '”.' : 'The exercise was unclear.' }} Select the correct exercise or record again.</p>
                        <p v-else-if="!reviewFields.length">No clear set measurements found. Record again or use the set fields.</p>
                        <div v-else class="set-voice__fields">
                            <label v-for="f in reviewFields" :key="f.id">{{ f.label }}
                                <select v-if="f.options" v-model="preview.draft[f.id]"><option value="">Omit</option><option v-for="(label, value) in f.options" :value="value" :key="value">{{ label }}</option></select>
                                <input v-else-if="f.min != null" type="number" :min="f.min" :max="f.max" :step="f.step || 1" v-model="preview.draft[f.id]">
                                <input v-else type="text" :maxlength="f.limit" v-model="preview.draft[f.id]">
                            </label>
                        </div>
                        <button v-if="reviewFields.length" type="button" class="set-voice__primary" @click="apply">Apply reviewed values</button>
                        <button type="button" @click="preview = null; error = ''">Discard preview</button>
                    </div>
                </template>
                <p v-if="error" class="set-voice__error" role="alert">{{ error }}</p>
            </div>
            <p v-if="pending || status" class="set-voice__status" role="status">{{ pending || status }}</p>
        </section>`,
    };
})();
