import { StreamServer } from "@/streamServer.js"
// import { decodeVideoChunk } from '@/utils/decodeVideoChunk.js';
// import { decodeAudioChunk } from '@/utils/decodeAudioChunk.js';
// import { decodeChunk } from '@/utils/conference/decodeConferenceChunk.js';
import { decodeConferenceVideoChunk } from '@/utils/conference/decodeConferenceVideoChunk.js';
import { decodeConferenceAudioChunk } from '@/utils/conference/decodeConferenceAudioChunk.js';

import { UserStreamCamera } from '@/userStreamCamera.js';
import { SoundPlayer } from '@/soundPlayer.js';
import { eventDispatcher } from '@/eventDispatcher.js'
import { ConferenceStreamParser } from "@/conferenceCall/conferenceStreamParser.js"
import { ConferenceParticipantManager } from "@/conferenceCall/conferenceParticipantManager.js"
import { ConferenceCallSignalingServer } from "@/conferenceCall/conferenceCallSignalingServer.js"


export class ConferenceCall {
	constructor(
		stream_server_credentials = {},
		currentParticipantName = null,
		viewParticipantManager,
		currentParticipantVideoElement,
		opts = {}) {

		this.streamServerVideoUri = stream_server_credentials.stream_server_video_uri || null; // streamServerVideoUri;
		this.streamServerAudioUri = stream_server_credentials.stream_server_audio_uri || null //streamServerAudioUri;


		this.streamServerVideoCertHash = stream_server_credentials.stream_server_video_server_cert_hash || null //streamServerAudioUri;
		this.streamServerAudioCertHash = stream_server_credentials.stream_server_audio_server_cert_hash || null //streamServerAudioUri;

		this.videoStream = null;
		this.audioStream = null;

		// this.initVideoStream();
		this.initAudioStream();

		this.userStreamCamera = new UserStreamCamera(
			currentParticipantVideoElement,
			null,
			null,
			// this.videoStream.unidirectionalWrite.bind(this.videoStream),
			// this.videoStream.write.bind(this.videoStream),
			// this.audioStream.write.bind(this.audioStream),
			// this.audioStream.unidirectionalWrite.bind(this.audioStream),
			{
				codec: 'vp8',
				width: 640,
				height: 360,
				frameRate: 30,
				videoEnabled: opts.cameraEnabled ?? false
			},
			{ audioEnabled: opts.audioEnabled ?? true }
		);

		if (this.videoStream) {
			this.userStreamCamera.setVideoStream(this.videoStream.write.bind(this.videoStream));
		}

		if (this.audioStream) {
			this.userStreamCamera.setAudioStream(this.audioStream.write.bind(this.audioStream));
		}

		this.soundPlayer = new SoundPlayer()

		this.currentParticipantName = currentParticipantName || "";
		this.viewParticipantManager = viewParticipantManager;
		this.participantManager = new ConferenceParticipantManager(
			viewParticipantManager,
			stream_server_credentials.participant_id)

		this.signalingServer = new ConferenceCallSignalingServer(
			stream_server_credentials.signaling_server_opts,
			{
				participant_name: this.currentParticipantName || null,
				audio_muted: !(opts.audioEnabled ?? true),
				video_muted: !(opts.cameraEnabled ?? false)
			});
		this.#subscribeToSignaling();
	}

	#subscribeToSignaling() {
		// Full roster on every join/rejoin: add listed participants and drop
		// tracked ones absent from the roster (covers missed participant_left
		// events during a reconnect gap).
		this.signalingServer.on('participants', (participants) => {
			const rosterIds = new Set(participants.map((p) => String(p.participant_id)));

			for (const p of participants) {
				this.participantManager.add(p.participant_id, p.participant_name);
				this.viewParticipantManager.setAudioMuted(p.participant_id, Boolean(p.audio_muted));
				this.viewParticipantManager.setVideoMuted(p.participant_id, Boolean(p.video_muted));
			}

			for (const participantId of [...this.participantManager.participants.keys()]) {
				if (!rosterIds.has(String(participantId))) {
					this.participantManager.remove(participantId);
				}
			}
		});

		this.signalingServer.on('participant_joined', (p) => {
			this.participantManager.add(p.participant_id, p.participant_name);
			this.viewParticipantManager.setAudioMuted(p.participant_id, Boolean(p.audio_muted));
			this.viewParticipantManager.setVideoMuted(p.participant_id, Boolean(p.video_muted));
		});

		this.signalingServer.on('participant_left', ({ participant_id }) => {
			this.participantManager.remove(participant_id);
		});

		// participant_name_updated payloads use `name` (not `participant_name`).
		this.signalingServer.on('participant_name_updated', ({ participant_id, name }) => {
			this.participantManager.add(participant_id, name);
			this.participantManager.renameParticipant(participant_id, name);
		});

		this.signalingServer.on('audio_muted', ({ participant_id }) => {
			this.viewParticipantManager.setAudioMuted(participant_id, true);
		});

		this.signalingServer.on('audio_unmuted', ({ participant_id }) => {
			this.viewParticipantManager.setAudioMuted(participant_id, false);
		});

		this.signalingServer.on('video_muted', ({ participant_id }) => {
			this.viewParticipantManager.setVideoMuted(participant_id, true);
		});

		this.signalingServer.on('video_unmuted', ({ participant_id }) => {
			this.viewParticipantManager.setVideoMuted(participant_id, false);
		});
	}

	initVideoStream() {
		if (this.videoStream) return

		if (this.streamServerVideoUri) {
			this.videoStream = new StreamServer(this.streamServerVideoUri,
				this.streamServerVideoCertHash,
				new ConferenceStreamParser(1024 * 1024, 256 * 1024),
				{
					initUnidirectionalStreamWriter: false,
					initUnidirectionalStreamReader: false,
					onConnected: () => this.userStreamCamera?.requestKeyFrame()
				});
		} else {
			console.error("Video Stream cannot be initialized. streamServerVideoUri is not setup")
		}
	}

	initAudioStream() {
		if (this.audioStream) return

		if (this.streamServerAudioUri) {
			this.audioStream = new StreamServer(this.streamServerAudioUri,
				this.streamServerAudioCertHash,
				new ConferenceStreamParser(1024 * 1024, 2048),
				{
					initUnidirectionalStreamWriter: false,
					initUnidirectionalStreamReader: false
				});

		};
	}

	start() {
		this.signalingServer.connect();

		this.startVideoStream();

		if (this.audioStream !== null) {
			this.audioStream.connect()
				.catch((e) => { console.info(`cannot connect to a server for audio streaming error: ${e}`) })
				.then(() => {

					this.userStreamCamera.startAudio();

					this.startAudioReading();


					// this.startUnidirectionalAudioReading();


				});
		}
	}

	end() {
		this.userStreamCamera.stop('user_ended_call')

		if (this.videoStream !== null) {
			this.videoStream.disconnect('user_ended_call');
		};


		if (this.audioStream !== null) {
			this.audioStream.disconnect('user_ended_call');
		};

		this.signalingServer.disconnect();

		eventDispatcher.emit("conference-call-ended", { reason: 'reason' })

	}

	startVideoStream() {
		if (this.videoStream == null) return

		this.videoStream.connect()
			.catch((e) => { console.info(`cannot connect to a server for video streaming error: ${e}`) })
			.then(() => {

				console.info('connected to a server to stream video');


				this.userStreamCamera.startVideo();

				this.startVideoReading();


				// this.startUnidirectionalVideoReading();


			});
	}

	enableVideoStream() {
		this.initVideoStream();
		if (this.videoStream) {
			this.userStreamCamera.setVideoStream(this.videoStream.write.bind(this.videoStream));
			this.startVideoStream();
		} else {
			console.error("VideoStream cannot be enabled")

		}

	}

	disableVideoStream() {
		this.userStreamCamera.stopVideo();
		this.videoStream.disconnect();

		this.videoStream = null;
	}

	enableVideo() {
		this.userStreamCamera.enableVideo();
		this.signalingServer.setVideoMuted(false);
	}

	disableVideo() {
		this.userStreamCamera.disableVideo();
		this.signalingServer.setVideoMuted(true);
	}

	enableAudio() {
		this.userStreamCamera.enableAudio();
		this.signalingServer.setAudioMuted(false);
	}

	disableAudio() {
		this.userStreamCamera.disableAudio();
		this.signalingServer.setAudioMuted(true);
	}

	setParticipantName(name) {
		this.currentParticipantName = name;
		this.signalingServer.setName(name);
	}


	// #process_stream_package(value) {
	// 	if (value) {
	// 		try {
	// 			const decoded = decodeChunk(value);

	// 			if (decoded.dataType == "audio") {
	// 				this.participantManager.playAudio(decoded.participantId, decoded);
	// 			} else if (decoded.dataType == "ringtone") {
	// 				// this.soundPlayer.play(decoded.body)
	// 			} else if (decoded.dataType == "close") {
	// 				// this.soundPlayer.play(decoded.body)
	// 				console.log(`audio closed ${decoded.body}`)

	// 				eventDispatcher.emit("conference-call-ended", { reason: decoded.body, from: this.phone, to: this.toPhone })
	// 			} else if (decoded.dataType == "event") {
	// 				this.#processEvent(decoded.participantId, decoded.body);
	// 			}

	// 		} catch (error) {
	// 			console.info("Stream Audio reader error:", error);

	// 			console.log(value)
	// 		}

	// 	}
	// }


	async startVideoReading() {
		this.videoStream.reader((value) => {
			if (value) {
				try {
					const decoded = decodeConferenceVideoChunk(value);

					this.participantManager.playVideo(decoded.participantId, decoded);

				} catch (error) {
					console.info("Stream Video reader error:", error);
				}

			}
		});
	}

	async startUnidirectionalVideoReading() {
		this.videoStream.unidirectionalReader((value) => {
			// if (value) {
			// 	try {
			// 		const decoded = decodeChunk(value);

			// 		console.log(value)

			// 		if (decoded.dataType == "video") {
			// 			this.participantManager.playVideo(decoded.participantId, decoded);
			// 		} else if (decoded.dataType == "close") {
			// 			// this.soundPlayer.play(decoded.body)
			// 			console.log(`video closed ${decoded.body}`)
			// 		}

			// 	} catch (error) {
			// 		console.info("Stream Video reader error:", error);
			// 	}

			// }
		});
	}

	async startUnidirectionalAudioReading() {
		this.audioStream.unidirectionalReader((value) => {
			// this.#process_stream_package(value);

			// if (value) {
			// 	try {
			// 		const decoded = decodeChunk(value);

			// 		console.log('startUnidirectionalAudioReading')
			// 		console.log(decoded)

			// 		// if (decoded.dataType == "video") {
			// 		// 	this.participantManager.playVideo(decoded.participantId, decoded);
			// 		// } else if (decoded.dataType == "close") {
			// 		// 	// this.soundPlayer.play(decoded.body)
			// 		// 	console.log(`video closed ${decoded.body}`)
			// 		// }

			// 	} catch (error) {
			// 		console.info("Stream Video reader error:", error);
			// 	}

			// }
		});
	}



	async startAudioReading() {
		this.audioStream.reader((value) => {
			// this.#process_stream_package(value);

			try {
				const decoded = decodeConferenceAudioChunk(value);

				this.participantManager.playAudio(decoded.participantId, decoded);

			} catch (error) {
				console.info("Stream Audio reader error:", error);
			}

		})
	}




}
