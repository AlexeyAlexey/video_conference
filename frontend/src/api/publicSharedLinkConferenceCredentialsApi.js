import baseApi from './baseApi'

// Getting shared link conference credentials
// endpoint: /conference/public/shared_link/conference_credentials/:link_id
// method: post
// params: password - optional, link_id - required
// response {
//   "stream_server_video_uri": string,
//   "stream_server_video_server_cert_hash": string,
//   "stream_server_audio_uri": string,
//   "stream_server_audio_server_cert_hash": string,
//   "stream_server_event_uri": string,
//   "stream_server_event_server_cert_hash": string,
//   "participant_id": integer,
//   "signaling_server_opts": {
//     "uri": string,   // websocket endpoint of the signaling server, e.g. ws://host/socket/websocket
//     "topic": string, // "shared_link_conference:<link_id>"
//     "token": string  // join JWT for the channel topic
//   }
// }

export const publicSharedLinkConferenceCredentialsApi = (params) => {
  return baseApi.post(`/conference/public/shared_link/conference_credentials/${params.link_id}`,
    params)
}


export default {
  publicSharedLinkConferenceCredentialsApi
}