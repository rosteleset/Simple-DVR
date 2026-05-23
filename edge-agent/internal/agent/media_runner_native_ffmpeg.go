//go:build ffmpeg_native

package agent

/*
#cgo LDFLAGS: -lavformat -lavcodec -lavutil -lsrt -pthread

#include <netdb.h>
#include <errno.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

#include <libavcodec/bsf.h>
#include <libavcodec/codec_par.h>
#include <libavformat/avformat.h>
#include <libavutil/avutil.h>
#include <libavutil/dict.h>
#include <libavutil/error.h>
#include <libavutil/mem.h>
#include <libavutil/opt.h>
#include <libavutil/rational.h>
#include <libavutil/time.h>
#include <srt/srt.h>

typedef struct SesameNativeStats {
	int64_t packets_total;
	int64_t video_packets;
	int64_t audio_packets;
	int64_t bytes;
	int64_t out_time_ms;
	int video_codec_id;
	int audio_codec_id;
	int64_t last_packet_unix_ms;
	int64_t last_keyframe_unix_ms;
} SesameNativeStats;

typedef struct SesameNativeContext {
	AVFormatContext *input;
	AVFormatContext *output;
	AVIOContext *srt_avio;
	int *stream_mapping;
	int stream_mapping_size;
	AVBSFContext **bitstream_filters;
	int bitstream_filters_size;
	int video_input_index;
	int64_t video_packet_index;
	int64_t wallclock_start_us;
	int64_t wallclock_media_us;
	int64_t wallclock_last_arrival_us;
	int64_t wallclock_last_ts;
	int64_t wallclock_duration_us;
	int64_t audio_wallclock_last_ts;
	double rewrite_fps;
	int rewrite_wallclock;
	int output_is_srt;
	int srt_custom_io;
	int srt_payload_size;
	int srt_eid;
	SRTSOCKET srt_socket;
	char last_error[256];
	volatile int abort_requested;
	SesameNativeStats stats;
} SesameNativeContext;

static void sesame_native_set_last_srt_error(SesameNativeContext *ctx, const char *prefix);

// The FFmpeg SRT URLProtocol uses process-wide state on the OpenWrt builds we
// use. Native SRT output uses a per-session SRTSOCKET and does not need this
// fallback lock; keep it only for any non-custom SRT paths.
static pthread_mutex_t sesame_native_srt_io_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_once_t sesame_native_srt_startup_once = PTHREAD_ONCE_INIT;
static int sesame_native_srt_startup_result = 0;

static void sesame_native_srt_startup_once_fn(void) {
	sesame_native_srt_startup_result = srt_startup();
}

static int sesame_native_srt_startup(SesameNativeContext *ctx) {
	pthread_once(&sesame_native_srt_startup_once, sesame_native_srt_startup_once_fn);
	if (sesame_native_srt_startup_result != 0) {
		sesame_native_set_last_srt_error(ctx, "srt_startup");
		return AVERROR(EIO);
	}
	return 0;
}

static void sesame_native_srt_io_lock_if_needed(SesameNativeContext *ctx) {
	if (ctx != NULL && ctx->output_is_srt && !ctx->srt_custom_io) {
		pthread_mutex_lock(&sesame_native_srt_io_mutex);
	}
}

static void sesame_native_srt_io_unlock_if_needed(SesameNativeContext *ctx) {
	if (ctx != NULL && ctx->output_is_srt && !ctx->srt_custom_io) {
		pthread_mutex_unlock(&sesame_native_srt_io_mutex);
	}
}

static int sesame_native_interrupt(void *opaque) {
	SesameNativeContext *ctx = (SesameNativeContext *)opaque;
	if (ctx == NULL) {
		return 0;
	}
	return ctx->abort_requested ? 1 : 0;
}

static SesameNativeContext *sesame_native_alloc(void) {
	avformat_network_init();
	SesameNativeContext *ctx = (SesameNativeContext *)av_mallocz(sizeof(SesameNativeContext));
	if (ctx != NULL) {
		ctx->video_input_index = -1;
		ctx->wallclock_last_ts = AV_NOPTS_VALUE;
		ctx->audio_wallclock_last_ts = AV_NOPTS_VALUE;
		ctx->srt_socket = SRT_INVALID_SOCK;
		ctx->srt_eid = -1;
		ctx->srt_payload_size = 1316;
		ctx->last_error[0] = '\0';
		ctx->stats.video_codec_id = AV_CODEC_ID_NONE;
		ctx->stats.audio_codec_id = AV_CODEC_ID_NONE;
	}
	return ctx;
}

static void sesame_native_abort(SesameNativeContext *ctx) {
	if (ctx != NULL) {
		ctx->abort_requested = 1;
	}
}

static void sesame_native_free(SesameNativeContext *ctx) {
	if (ctx == NULL) {
		return;
	}
	if (ctx->output != NULL) {
		if (!(ctx->output->oformat->flags & AVFMT_NOFILE) && ctx->output->pb != NULL) {
			if (ctx->srt_avio != NULL) {
				av_freep(&ctx->srt_avio->buffer);
				avio_context_free(&ctx->srt_avio);
				ctx->output->pb = NULL;
			} else {
				sesame_native_srt_io_lock_if_needed(ctx);
				avio_closep(&ctx->output->pb);
				sesame_native_srt_io_unlock_if_needed(ctx);
			}
		}
		avformat_free_context(ctx->output);
		ctx->output = NULL;
	}
	if (ctx->srt_socket != SRT_INVALID_SOCK) {
		if (ctx->srt_eid >= 0) {
			srt_epoll_release(ctx->srt_eid);
			ctx->srt_eid = -1;
		}
		srt_close(ctx->srt_socket);
		ctx->srt_socket = SRT_INVALID_SOCK;
	}
	if (ctx->input != NULL) {
		avformat_close_input(&ctx->input);
	}
	if (ctx->bitstream_filters != NULL) {
		for (int i = 0; i < ctx->bitstream_filters_size; i++) {
			if (ctx->bitstream_filters[i] != NULL) {
				av_bsf_free(&ctx->bitstream_filters[i]);
			}
		}
		av_free(ctx->bitstream_filters);
		ctx->bitstream_filters = NULL;
	}
	if (ctx->stream_mapping != NULL) {
		av_free(ctx->stream_mapping);
		ctx->stream_mapping = NULL;
	}
	av_free(ctx);
}

static int sesame_native_init_setts_filter(AVStream *in_stream, double rewrite_fps, AVBSFContext **out_filter) {
	if (in_stream == NULL || out_filter == NULL || rewrite_fps <= 0) {
		return AVERROR(EINVAL);
	}

	const AVBitStreamFilter *filter = av_bsf_get_by_name("setts");
	if (filter == NULL) {
		return AVERROR(EINVAL);
	}

	AVBSFContext *bsf = NULL;
	int ret = av_bsf_alloc(filter, &bsf);
	if (ret < 0) {
		return ret;
	}

	ret = avcodec_parameters_copy(bsf->par_in, in_stream->codecpar);
	if (ret < 0) {
		av_bsf_free(&bsf);
		return ret;
	}
	bsf->time_base_in = in_stream->time_base;

	char pts_expr[96];
	char duration_expr[96];
	snprintf(pts_expr, sizeof(pts_expr), "N/(%.12g*TB)", rewrite_fps);
	snprintf(duration_expr, sizeof(duration_expr), "1/(%.12g*TB)", rewrite_fps);

	ret = av_opt_set(bsf->priv_data, "pts", pts_expr, 0);
	if (ret >= 0) {
		ret = av_opt_set(bsf->priv_data, "dts", pts_expr, 0);
	}
	if (ret >= 0) {
		ret = av_opt_set(bsf->priv_data, "duration", duration_expr, 0);
	}
	if (ret >= 0) {
		ret = av_bsf_init(bsf);
	}
	if (ret < 0) {
		av_bsf_free(&bsf);
		return ret;
	}

	*out_filter = bsf;
	return 0;
}

static int sesame_native_write_trailer(SesameNativeContext *ctx) {
	if (ctx == NULL || ctx->output == NULL) {
		return 0;
	}
	sesame_native_srt_io_lock_if_needed(ctx);
	int ret = av_write_trailer(ctx->output);
	sesame_native_srt_io_unlock_if_needed(ctx);
	return ret;
}

static int sesame_native_has_scheme(const char *url, const char *scheme) {
	if (url == NULL || scheme == NULL) {
		return 0;
	}
	size_t len = strlen(scheme);
	return strncasecmp(url, scheme, len) == 0;
}

static int64_t sesame_native_i64_min(int64_t a, int64_t b) {
	return a < b ? a : b;
}

static int64_t sesame_native_i64_max(int64_t a, int64_t b) {
	return a > b ? a : b;
}

static int64_t sesame_native_i64_clamp(int64_t value, int64_t min, int64_t max) {
	if (value < min) {
		return min;
	}
	if (value > max) {
		return max;
	}
	return value;
}

static int64_t sesame_native_nominal_frame_us(double fps) {
	if (fps <= 0) {
		return 33333;
	}
	int64_t frame_us = (int64_t)(1000000.0 / fps);
	return sesame_native_i64_clamp(frame_us, 8333, 200000);
}

static void sesame_native_set_last_error(SesameNativeContext *ctx, const char *message) {
	if (ctx == NULL || message == NULL) {
		return;
	}
	snprintf(ctx->last_error, sizeof(ctx->last_error), "%s", message);
}

static void sesame_native_set_last_srt_error(SesameNativeContext *ctx, const char *prefix) {
	if (ctx == NULL) {
		return;
	}
	const char *srt_error = srt_getlasterror_str();
	if (srt_error == NULL || srt_error[0] == '\0') {
		srt_error = "unknown SRT error";
	}
	snprintf(ctx->last_error, sizeof(ctx->last_error), "%s: %s", prefix != NULL ? prefix : "srt", srt_error);
}

static int sesame_native_parse_int(const char *value, int fallback) {
	if (value == NULL || value[0] == '\0') {
		return fallback;
	}
	char *end = NULL;
	long parsed = strtol(value, &end, 10);
	if (end == value || parsed <= 0 || parsed > INT32_MAX) {
		return fallback;
	}
	return (int)parsed;
}

static int sesame_native_parse_srt_latency_ms(const char *value) {
	int latency = sesame_native_parse_int(value, 1000);
	// FFmpeg's SRT URL option is in microseconds; libsrt socket options use ms.
	if (latency > 10000) {
		latency = (latency + 999) / 1000;
	}
	return latency;
}

static int sesame_native_srt_setsockopt_string(SRTSOCKET sock, SRT_SOCKOPT opt, const char *value) {
	if (value == NULL || value[0] == '\0') {
		return 0;
	}
	return srt_setsockopt(sock, 0, opt, value, (int)strlen(value));
}

static int sesame_native_srt_socket_nonblock(SRTSOCKET sock) {
	int blocking = 0;
	if (srt_setsockopt(sock, 0, SRTO_SNDSYN, &blocking, sizeof(blocking)) < 0) {
		return AVERROR(EIO);
	}
	if (srt_setsockopt(sock, 0, SRTO_RCVSYN, &blocking, sizeof(blocking)) < 0) {
		return AVERROR(EIO);
	}
	return 0;
}

static int sesame_native_srt_epoll_create(SesameNativeContext *ctx, SRTSOCKET sock) {
	int modes = SRT_EPOLL_ERR | SRT_EPOLL_OUT;
	int eid = srt_epoll_create();
	if (eid < 0) {
		sesame_native_set_last_srt_error(ctx, "srt_epoll_create");
		return -1;
	}
	if (srt_epoll_add_usock(eid, sock, &modes) < 0) {
		sesame_native_set_last_srt_error(ctx, "srt_epoll_add_usock");
		srt_epoll_release(eid);
		return -1;
	}
	return eid;
}

static int sesame_native_srt_wait_writable(SesameNativeContext *ctx, int eid, int timeout_ms) {
	if (ctx == NULL || eid < 0) {
		return AVERROR(EINVAL);
	}
	int waited_ms = 0;
	for (;;) {
		if (ctx->abort_requested) {
			return AVERROR_EXIT;
		}
		SRTSOCKET ready[1];
		SRTSOCKET errors[1];
		int ready_len = 1;
		int error_len = 1;
		int ret = srt_epoll_wait(eid, errors, &error_len, ready, &ready_len, 100, 0, 0, 0, 0);
		if (ret >= 0) {
			if (error_len > 0) {
				sesame_native_set_last_error(ctx, "srt_epoll_wait: socket error");
				return AVERROR(EIO);
			}
			if (ready_len > 0) {
				return 0;
			}
		} else if (srt_getlasterror(NULL) != SRT_ETIMEOUT) {
			sesame_native_set_last_srt_error(ctx, "srt_epoll_wait");
			return AVERROR(EIO);
		}
		if (timeout_ms > 0) {
			waited_ms += 100;
			if (waited_ms >= timeout_ms) {
				sesame_native_set_last_error(ctx, "srt_epoll_wait: timeout");
				return AVERROR(ETIMEDOUT);
			}
		}
	}
}

#if LIBAVFORMAT_VERSION_MAJOR >= 61
static int sesame_native_srt_write_packet(void *opaque, const uint8_t *buf, int buf_size) {
#else
static int sesame_native_srt_write_packet(void *opaque, uint8_t *buf, int buf_size) {
#endif
	SesameNativeContext *ctx = (SesameNativeContext *)opaque;
	if (ctx == NULL || ctx->srt_socket == SRT_INVALID_SOCK || buf == NULL || buf_size < 0) {
		return AVERROR(EINVAL);
	}
	if (ctx->abort_requested) {
		return AVERROR_EXIT;
	}
	int payload_size = ctx->srt_payload_size > 0 ? ctx->srt_payload_size : 1316;
	int offset = 0;
	while (offset < buf_size) {
		if (ctx->abort_requested) {
			return AVERROR_EXIT;
		}
		int chunk = buf_size - offset;
		if (chunk > payload_size) {
			chunk = payload_size;
		}
		int wait_ret = sesame_native_srt_wait_writable(ctx, ctx->srt_eid, 5000);
		if (wait_ret < 0) {
			return wait_ret;
		}
		int sent = srt_sendmsg(ctx->srt_socket, (const char *)(buf + offset), chunk, -1, 1);
		if (sent < 0) {
			if (srt_getlasterror(NULL) == SRT_EASYNCSND) {
				continue;
			}
			sesame_native_set_last_srt_error(ctx, "srt_sendmsg");
			return AVERROR(EIO);
		}
		if (sent == 0) {
			sesame_native_set_last_error(ctx, "srt_sendmsg: sent zero bytes");
			return AVERROR(EIO);
		}
		offset += sent;
	}
	return buf_size;
}

static int sesame_native_open_srt_custom_io(
	SesameNativeContext *ctx,
	const char *srt_host,
	const char *srt_port,
	const char *srt_transtype,
	const char *srt_latency,
	const char *srt_pkt_size,
	const char *srt_streamid,
	const char *srt_passphrase,
	const char *srt_pbkeylen
) {
	if (ctx == NULL || srt_host == NULL || srt_host[0] == '\0' || srt_port == NULL || srt_port[0] == '\0') {
		return AVERROR(EINVAL);
	}

	int payload_size = sesame_native_parse_int(srt_pkt_size, 1316);
	if (payload_size <= 0 || payload_size > 1456) {
		payload_size = 1316;
	}
	ctx->srt_payload_size = payload_size;

	int startup_ret = sesame_native_srt_startup(ctx);
	if (startup_ret < 0) {
		return startup_ret;
	}

	struct addrinfo hints;
	memset(&hints, 0, sizeof(hints));
	hints.ai_socktype = SOCK_DGRAM;
	hints.ai_family = AF_UNSPEC;

	struct addrinfo *result = NULL;
	int gai = getaddrinfo(srt_host, srt_port, &hints, &result);
	if (gai != 0) {
		snprintf(ctx->last_error, sizeof(ctx->last_error), "getaddrinfo: %s", gai_strerror(gai));
		return AVERROR(EIO);
	}

	int ret = AVERROR(EIO);
	for (struct addrinfo *ai = result; ai != NULL; ai = ai->ai_next) {
		if (ctx->abort_requested) {
			ret = AVERROR_EXIT;
			break;
		}
		SRTSOCKET sock = srt_create_socket();
		if (sock == SRT_INVALID_SOCK) {
			sesame_native_set_last_srt_error(ctx, "srt_create_socket");
			continue;
		}

		int timeout_ms = 15000;
		int latency_ms = sesame_native_parse_srt_latency_ms(srt_latency);
		int pbkeylen = sesame_native_parse_int(srt_pbkeylen, 0);
		SRT_TRANSTYPE transtype = SRTT_LIVE;
		if (srt_transtype != NULL && strcasecmp(srt_transtype, "file") == 0) {
			transtype = SRTT_FILE;
		}

		srt_setsockopt(sock, 0, SRTO_TRANSTYPE, &transtype, sizeof(transtype));
		srt_setsockopt(sock, 0, SRTO_CONNTIMEO, &timeout_ms, sizeof(timeout_ms));
		srt_setsockopt(sock, 0, SRTO_SNDTIMEO, &timeout_ms, sizeof(timeout_ms));
		if (srt_latency != NULL && srt_latency[0] != '\0') {
			srt_setsockopt(sock, 0, SRTO_LATENCY, &latency_ms, sizeof(latency_ms));
		}
		srt_setsockopt(sock, 0, SRTO_PAYLOADSIZE, &payload_size, sizeof(payload_size));
		sesame_native_srt_setsockopt_string(sock, SRTO_STREAMID, srt_streamid);
		sesame_native_srt_setsockopt_string(sock, SRTO_PASSPHRASE, srt_passphrase);
		if (pbkeylen > 0) {
			srt_setsockopt(sock, 0, SRTO_PBKEYLEN, &pbkeylen, sizeof(pbkeylen));
		}
		if (sesame_native_srt_socket_nonblock(sock) < 0) {
			sesame_native_set_last_srt_error(ctx, "srt_socket_nonblock");
			srt_close(sock);
			continue;
		}
		int connect_eid = sesame_native_srt_epoll_create(ctx, sock);
		if (connect_eid < 0) {
			srt_close(sock);
			continue;
		}

		int connect_ret = srt_connect(sock, ai->ai_addr, ai->ai_addrlen);
		if (connect_ret == 0 || srt_getlasterror(NULL) == SRT_EASYNCSND) {
			int wait_ret = sesame_native_srt_wait_writable(ctx, connect_eid, timeout_ms);
			srt_epoll_release(connect_eid);
			if (wait_ret < 0) {
				srt_close(sock);
				ret = wait_ret;
				continue;
			}
			int optlen = sizeof(payload_size);
			if (srt_getsockopt(sock, 0, SRTO_PAYLOADSIZE, &payload_size, &optlen) == 0 && payload_size > 0) {
				ctx->srt_payload_size = payload_size;
			}
			int write_eid = sesame_native_srt_epoll_create(ctx, sock);
			if (write_eid < 0) {
				srt_close(sock);
				continue;
			}
			ctx->srt_socket = sock;
			ctx->srt_eid = write_eid;
			ret = 0;
			break;
		}
		sesame_native_set_last_srt_error(ctx, "srt_connect");
		srt_epoll_release(connect_eid);
		srt_close(sock);
	}
	freeaddrinfo(result);
	if (ret < 0) {
		return ret;
	}

	unsigned char *buffer = (unsigned char *)av_malloc(32768);
	if (buffer == NULL) {
		sesame_native_set_last_error(ctx, "srt_avio_buffer_alloc_failed");
		return AVERROR(ENOMEM);
	}
	ctx->srt_avio = avio_alloc_context(buffer, 32768, 1, ctx, NULL, sesame_native_srt_write_packet, NULL);
	if (ctx->srt_avio == NULL) {
		av_free(buffer);
		sesame_native_set_last_error(ctx, "srt_avio_alloc_failed");
		return AVERROR(ENOMEM);
	}
	ctx->srt_avio->max_packet_size = payload_size;
	ctx->output->pb = ctx->srt_avio;
	ctx->output->packet_size = payload_size;
	ctx->output->flags |= AVFMT_FLAG_CUSTOM_IO;
	ctx->srt_custom_io = 1;
	return 0;
}

static int sesame_native_open_input(SesameNativeContext *ctx, const char *input_url, const char *rtsp_transport) {
	if (ctx == NULL || input_url == NULL) {
		return AVERROR(EINVAL);
	}
	AVDictionary *opts = NULL;
	av_dict_set(&opts, "rtsp_transport", rtsp_transport != NULL && rtsp_transport[0] != '\0' ? rtsp_transport : "tcp", 0);
	av_dict_set(&opts, "timeout", "5000000", 0);
	av_dict_set(&opts, "stimeout", "5000000", 0);
	av_dict_set(&opts, "fflags", "+genpts+igndts+discardcorrupt", 0);
	av_dict_set(&opts, "analyzeduration", "5000000", 0);
	av_dict_set(&opts, "probesize", "5000000", 0);
	if (rtsp_transport != NULL && strcmp(rtsp_transport, "udp") == 0) {
		av_dict_set(&opts, "buffer_size", "2097152", 0);
		av_dict_set(&opts, "reorder_queue_size", "1024", 0);
	}

	ctx->input = avformat_alloc_context();
	if (ctx->input == NULL) {
		av_dict_free(&opts);
		return AVERROR(ENOMEM);
	}
	ctx->input->interrupt_callback.callback = sesame_native_interrupt;
	ctx->input->interrupt_callback.opaque = ctx;
	ctx->input->flags |= AVFMT_FLAG_GENPTS | AVFMT_FLAG_IGNDTS | AVFMT_FLAG_DISCARD_CORRUPT;

	int ret = avformat_open_input(&ctx->input, input_url, NULL, &opts);
	av_dict_free(&opts);
	if (ret < 0) {
		return ret;
	}
	ctx->input->interrupt_callback.callback = sesame_native_interrupt;
	ctx->input->interrupt_callback.opaque = ctx;
	ctx->input->flags |= AVFMT_FLAG_GENPTS | AVFMT_FLAG_IGNDTS | AVFMT_FLAG_DISCARD_CORRUPT;

	ret = avformat_find_stream_info(ctx->input, NULL);
	if (ret < 0) {
		return ret;
	}
	return 0;
}

static void sesame_native_dict_set_if_nonempty(AVDictionary **opts, const char *key, const char *value) {
	if (opts != NULL && key != NULL && key[0] != '\0' && value != NULL && value[0] != '\0') {
		av_dict_set(opts, key, value, 0);
	}
}

static int sesame_native_open_output(
	SesameNativeContext *ctx,
	const char *output_url,
	double rewrite_fps,
	int rewrite_wallclock,
	int copy_audio,
	const char *srt_mode,
	const char *srt_transtype,
	const char *srt_latency,
	const char *srt_pkt_size,
	const char *srt_streamid,
	const char *srt_passphrase,
	const char *srt_pbkeylen,
	const char *srt_host,
	const char *srt_port
) {
	if (ctx == NULL || ctx->input == NULL || output_url == NULL) {
		return AVERROR(EINVAL);
	}
	ctx->rewrite_fps = rewrite_fps;
	ctx->rewrite_wallclock = rewrite_wallclock;
	ctx->stream_mapping_size = (int)ctx->input->nb_streams;
	ctx->stream_mapping = (int *)av_malloc_array(ctx->stream_mapping_size, sizeof(int));
	if (ctx->stream_mapping == NULL) {
		return AVERROR(ENOMEM);
	}
	ctx->bitstream_filters_size = ctx->stream_mapping_size;
	ctx->bitstream_filters = (AVBSFContext **)av_calloc(ctx->bitstream_filters_size, sizeof(AVBSFContext *));
	if (ctx->bitstream_filters == NULL) {
		return AVERROR(ENOMEM);
	}
	for (int i = 0; i < ctx->stream_mapping_size; i++) {
		ctx->stream_mapping[i] = -1;
	}

	ctx->output_is_srt = sesame_native_has_scheme(output_url, "srt://");
	const char *output_format = ctx->output_is_srt ? "mpegts" : "flv";
	int ret = avformat_alloc_output_context2(&ctx->output, NULL, output_format, output_url);
	if (ret < 0 || ctx->output == NULL) {
		return ret < 0 ? ret : AVERROR_UNKNOWN;
	}
	ctx->output->interrupt_callback.callback = sesame_native_interrupt;
	ctx->output->interrupt_callback.opaque = ctx;
	ctx->output->avoid_negative_ts = AVFMT_AVOID_NEG_TS_MAKE_ZERO;
	ctx->output->max_interleave_delta = 0;

	int output_index = 0;
	int video_seen = 0;
	int audio_seen = 0;
	for (unsigned int i = 0; i < ctx->input->nb_streams; i++) {
		AVStream *in_stream = ctx->input->streams[i];
		enum AVMediaType codec_type = in_stream->codecpar->codec_type;
		int include = 0;
		if (codec_type == AVMEDIA_TYPE_VIDEO && !video_seen) {
			include = 1;
			video_seen = 1;
			ctx->video_input_index = (int)i;
			ctx->stats.video_codec_id = in_stream->codecpar->codec_id;
		} else if (copy_audio && codec_type == AVMEDIA_TYPE_AUDIO && !audio_seen) {
			include = 1;
			audio_seen = 1;
			ctx->stats.audio_codec_id = in_stream->codecpar->codec_id;
		}
		if (!include) {
			continue;
		}

		AVBSFContext *bsf = NULL;
		if (codec_type == AVMEDIA_TYPE_VIDEO && rewrite_fps > 0 && !rewrite_wallclock) {
			ret = sesame_native_init_setts_filter(in_stream, rewrite_fps, &bsf);
			if (ret < 0) {
				return ret;
			}
			ctx->bitstream_filters[i] = bsf;
		}

		AVStream *out_stream = avformat_new_stream(ctx->output, NULL);
		if (out_stream == NULL) {
			return AVERROR(ENOMEM);
		}
		ret = avcodec_parameters_copy(out_stream->codecpar, bsf != NULL ? bsf->par_out : in_stream->codecpar);
		if (ret < 0) {
			return ret;
		}
		if (strcmp(output_format, "flv") == 0 && out_stream->codecpar->codec_id == AV_CODEC_ID_HEVC) {
			out_stream->codecpar->codec_tag = ((uint32_t)'h' << 24) | ((uint32_t)'v' << 16) | ((uint32_t)'c' << 8) | ((uint32_t)'1');
		} else {
			out_stream->codecpar->codec_tag = 0;
		}
		out_stream->time_base = bsf != NULL ? bsf->time_base_out : in_stream->time_base;
		ctx->stream_mapping[i] = output_index++;
	}
	if (ctx->video_input_index < 0) {
		return AVERROR_STREAM_NOT_FOUND;
	}

	if (ctx->output_is_srt) {
		ret = sesame_native_open_srt_custom_io(ctx, srt_host, srt_port, srt_transtype, srt_latency, srt_pkt_size, srt_streamid, srt_passphrase, srt_pbkeylen);
		if (ret < 0) {
			return ret;
		}
	} else if (!(ctx->output->oformat->flags & AVFMT_NOFILE)) {
		AVDictionary *io_opts = NULL;
		sesame_native_srt_io_lock_if_needed(ctx);
		ret = avio_open2(&ctx->output->pb, output_url, AVIO_FLAG_WRITE, &ctx->output->interrupt_callback, &io_opts);
		sesame_native_srt_io_unlock_if_needed(ctx);
		av_dict_free(&io_opts);
		if (ret < 0) {
			return ret;
		}
	}

	AVDictionary *mux_opts = NULL;
	if (strcmp(output_format, "flv") == 0) {
		av_dict_set(&mux_opts, "flvflags", "no_duration_filesize", 0);
	}
	sesame_native_srt_io_lock_if_needed(ctx);
	ret = avformat_write_header(ctx->output, &mux_opts);
	sesame_native_srt_io_unlock_if_needed(ctx);
	av_dict_free(&mux_opts);
	return ret;
}

static int sesame_native_open(
	SesameNativeContext *ctx,
	const char *input_url,
	const char *output_url,
	const char *rtsp_transport,
	double rewrite_fps,
	int rewrite_wallclock,
	int copy_audio,
	const char *srt_mode,
	const char *srt_transtype,
	const char *srt_latency,
	const char *srt_pkt_size,
	const char *srt_streamid,
	const char *srt_passphrase,
	const char *srt_pbkeylen,
	const char *srt_host,
	const char *srt_port
) {
	int ret = sesame_native_open_input(ctx, input_url, rtsp_transport);
	if (ret < 0) {
		return ret;
	}
	return sesame_native_open_output(ctx, output_url, rewrite_fps, rewrite_wallclock, copy_audio, srt_mode, srt_transtype, srt_latency, srt_pkt_size, srt_streamid, srt_passphrase, srt_pbkeylen, srt_host, srt_port);
}

static int sesame_native_step(SesameNativeContext *ctx) {
	if (ctx == NULL || ctx->input == NULL || ctx->output == NULL) {
		return AVERROR(EINVAL);
	}
	AVPacket *pkt = av_packet_alloc();
	if (pkt == NULL) {
		return AVERROR(ENOMEM);
	}

	for (;;) {
		int ret = av_read_frame(ctx->input, pkt);
		if (ret < 0) {
			av_packet_free(&pkt);
			return ret;
		}
		int input_index = pkt->stream_index;
		if (input_index < 0 || input_index >= ctx->stream_mapping_size || ctx->stream_mapping[input_index] < 0) {
			av_packet_unref(pkt);
			continue;
		}

		int output_index = ctx->stream_mapping[input_index];
		AVStream *in_stream = ctx->input->streams[input_index];
		AVStream *out_stream = ctx->output->streams[output_index];
		int is_video = input_index == ctx->video_input_index;
		AVRational packet_time_base = in_stream->time_base;
		AVBSFContext *bsf = NULL;
		if (ctx->bitstream_filters != NULL && input_index < ctx->bitstream_filters_size) {
			bsf = ctx->bitstream_filters[input_index];
		}
		if (bsf != NULL) {
			ret = av_bsf_send_packet(bsf, pkt);
			if (ret < 0) {
				av_packet_free(&pkt);
				return ret;
			}
			ret = av_bsf_receive_packet(bsf, pkt);
			if (ret == AVERROR(EAGAIN)) {
				av_packet_unref(pkt);
				continue;
			}
			if (ret < 0) {
				av_packet_free(&pkt);
				return ret;
			}
			packet_time_base = bsf->time_base_out;
		}
		int is_keyframe = is_video && (pkt->flags & AV_PKT_FLAG_KEY);
		int packet_size = pkt->size;
		int64_t out_time_ms = ctx->stats.out_time_ms;

		if (is_video && ctx->rewrite_wallclock) {
			int64_t now_us = av_gettime_relative();
			int64_t nominal_us = sesame_native_nominal_frame_us(ctx->rewrite_fps);
			if (ctx->wallclock_start_us <= 0) {
				ctx->wallclock_start_us = now_us;
			}
			if (ctx->wallclock_last_ts == AV_NOPTS_VALUE) {
				ctx->wallclock_last_arrival_us = now_us;
				ctx->wallclock_duration_us = nominal_us;
				ctx->wallclock_media_us = 0;
			}
			int64_t elapsed_us = now_us - ctx->wallclock_start_us;
			if (elapsed_us < 0) {
				elapsed_us = 0;
			}
			int64_t duration_us = ctx->wallclock_duration_us > 0 ? ctx->wallclock_duration_us : nominal_us;
			if (ctx->wallclock_last_ts != AV_NOPTS_VALUE) {
				int64_t arrival_delta_us = now_us - ctx->wallclock_last_arrival_us;
				ctx->wallclock_last_arrival_us = now_us;

				if (arrival_delta_us >= nominal_us) {
					int64_t sample_us = sesame_native_i64_clamp(
						arrival_delta_us,
						nominal_us,
						sesame_native_i64_max(250000, nominal_us * 8)
					);
					duration_us = ((duration_us * 7) + sample_us) / 8;
				}

				int64_t projected_media_us = ctx->wallclock_media_us + duration_us;
				int64_t drift_us = elapsed_us - projected_media_us;
				if (drift_us > duration_us * 3) {
					duration_us += sesame_native_i64_min(drift_us / 8, duration_us * 2);
				}

				duration_us = sesame_native_i64_max(duration_us, nominal_us);
				ctx->wallclock_media_us += duration_us;
				ctx->wallclock_duration_us = duration_us;
			}

			AVRational wallclock_time_base = (AVRational){1, 1000000};
			int64_t ts = av_rescale_q(ctx->wallclock_media_us, wallclock_time_base, out_stream->time_base);
			if (ctx->wallclock_last_ts != AV_NOPTS_VALUE && ts <= ctx->wallclock_last_ts) {
				ts = ctx->wallclock_last_ts + 1;
			}
			int64_t duration = av_rescale_q(
				sesame_native_i64_max(ctx->wallclock_duration_us, nominal_us),
				wallclock_time_base,
				out_stream->time_base
			);
			if (duration <= 0) {
				duration = 1;
			}
			pkt->pts = ts;
			pkt->dts = ts;
			pkt->duration = duration;
			ctx->wallclock_last_ts = ts;
			out_time_ms = ctx->wallclock_media_us / 1000;
		} else if (is_video && ctx->rewrite_fps > 0 && bsf == NULL) {
			AVRational fps = av_d2q(ctx->rewrite_fps, 1001000);
			if (fps.num <= 0 || fps.den <= 0) {
				fps.num = 15;
				fps.den = 1;
			}
			AVRational frame_duration = (AVRational){fps.den, fps.num};
			int64_t duration = av_rescale_q(1, frame_duration, out_stream->time_base);
			if (duration <= 0) {
				duration = 1;
			}
			int64_t ts = ctx->video_packet_index * duration;
			pkt->pts = ts;
			pkt->dts = ts;
			pkt->duration = duration;
			ctx->video_packet_index++;
			out_time_ms = av_rescale_q(ts, out_stream->time_base, (AVRational){1, 1000});
		} else if (!is_video && ctx->rewrite_wallclock) {
			int64_t now_us = av_gettime_relative();
			if (ctx->wallclock_start_us <= 0) {
				ctx->wallclock_start_us = now_us;
			}
			int64_t elapsed_us = now_us - ctx->wallclock_start_us;
			if (elapsed_us < 0) {
				elapsed_us = 0;
			}
			AVRational wallclock_time_base = (AVRational){1, 1000000};
			int64_t ts = av_rescale_q(elapsed_us, wallclock_time_base, out_stream->time_base);
			int64_t duration = pkt->duration > 0 ? av_rescale_q(pkt->duration, packet_time_base, out_stream->time_base) : 1;
			if (duration <= 0) {
				duration = 1;
			}
			if (ctx->audio_wallclock_last_ts != AV_NOPTS_VALUE && ts <= ctx->audio_wallclock_last_ts) {
				ts = ctx->audio_wallclock_last_ts + duration;
			}
			pkt->pts = ts;
			pkt->dts = ts;
			pkt->duration = duration;
			ctx->audio_wallclock_last_ts = ts;
			out_time_ms = av_rescale_q(ts, out_stream->time_base, (AVRational){1, 1000});
		} else {
			av_packet_rescale_ts(pkt, packet_time_base, out_stream->time_base);
			if (pkt->pts != AV_NOPTS_VALUE) {
				out_time_ms = av_rescale_q(pkt->pts, out_stream->time_base, (AVRational){1, 1000});
			} else if (pkt->dts != AV_NOPTS_VALUE) {
				out_time_ms = av_rescale_q(pkt->dts, out_stream->time_base, (AVRational){1, 1000});
			}
		}

		pkt->stream_index = output_index;
		pkt->pos = -1;

		ctx->stats.packets_total++;
		if (is_video) {
			ctx->stats.video_packets++;
		} else {
			ctx->stats.audio_packets++;
		}
		ctx->stats.bytes += packet_size;
		ctx->stats.out_time_ms = out_time_ms;
		int64_t now_ms = av_gettime() / 1000;
		ctx->stats.last_packet_unix_ms = now_ms;
		if (is_keyframe) {
			ctx->stats.last_keyframe_unix_ms = now_ms;
		}

		sesame_native_srt_io_lock_if_needed(ctx);
		ret = av_interleaved_write_frame(ctx->output, pkt);
		sesame_native_srt_io_unlock_if_needed(ctx);
		av_packet_free(&pkt);
		return ret;
	}
}

static void sesame_native_get_stats(SesameNativeContext *ctx, SesameNativeStats *stats) {
	if (stats == NULL) {
		return;
	}
	memset(stats, 0, sizeof(*stats));
	if (ctx != NULL) {
		*stats = ctx->stats;
	}
}

static void sesame_native_error_string(int err, char *buf, size_t buf_size) {
	if (buf == NULL || buf_size == 0) {
		return;
	}
	if (av_strerror(err, buf, buf_size) < 0) {
		snprintf(buf, buf_size, "ffmpeg error %d", err);
	}
}

static const char *sesame_native_last_error(SesameNativeContext *ctx) {
	if (ctx == NULL || ctx->last_error[0] == '\0') {
		return "";
	}
	return ctx->last_error;
}

static const char *sesame_native_codec_name(int codec_id) {
	if (codec_id == AV_CODEC_ID_NONE) {
		return "";
	}
	return avcodec_get_name((enum AVCodecID)codec_id);
}
*/
import "C"

import (
	"context"
	"fmt"
	"net/url"
	"strings"
	"sync"
	"time"
	"unsafe"
)

var nativeSRTOpenMu sync.Mutex

const nativeSRTOpenSpacing = 750 * time.Millisecond

var nativeSRTLastOpen time.Time

type NativeFFmpegRunner struct {
	agent *Agent
}

type nativeSRTOptions struct {
	host       string
	port       string
	mode       string
	transtype  string
	latency    string
	pktSize    string
	streamID   string
	passphrase string
	pbkeylen   string
}

func NewNativeFFmpegRunner(agent *Agent) *NativeFFmpegRunner {
	return &NativeFFmpegRunner{agent: agent}
}

func (r *NativeFFmpegRunner) Name() string {
	return MediaRunnerNativeFFmpeg
}

func (r *NativeFFmpegRunner) Run(ctx context.Context, req MediaRunRequest) error {
	camera := req.Camera
	r.agent.logs.Printf(
		"starting media runner=%s camera=%s publish=%s",
		r.Name(),
		camera.ID,
		redactURL(req.PublishURL),
	)

	native := C.sesame_native_alloc()
	if native == nil {
		return fmt.Errorf("native_ffmpeg_alloc_failed")
	}
	defer C.sesame_native_free(native)

	done := make(chan struct{})
	abortDone := make(chan struct{})
	go func() {
		defer close(abortDone)
		select {
		case <-ctx.Done():
			C.sesame_native_abort(native)
		case <-done:
		}
	}()
	defer func() {
		close(done)
		<-abortDone
	}()

	inputURL := C.CString(camera.RTSPURL)
	outputURL := C.CString(req.PublishURL)
	transport := C.CString(normalizeRTSPTransport(camera.RTSPTransport))
	srtOptions := nativeSRTOptionsFromURL(req.PublishURL)
	srtMode := C.CString(srtOptions.mode)
	srtTranstype := C.CString(srtOptions.transtype)
	srtLatency := C.CString(srtOptions.latency)
	srtPktSize := C.CString(srtOptions.pktSize)
	srtStreamID := C.CString(srtOptions.streamID)
	srtPassphrase := C.CString(srtOptions.passphrase)
	srtPBKeyLen := C.CString(srtOptions.pbkeylen)
	srtHost := C.CString(srtOptions.host)
	srtPort := C.CString(srtOptions.port)
	defer C.free(unsafe.Pointer(inputURL))
	defer C.free(unsafe.Pointer(outputURL))
	defer C.free(unsafe.Pointer(transport))
	defer C.free(unsafe.Pointer(srtMode))
	defer C.free(unsafe.Pointer(srtTranstype))
	defer C.free(unsafe.Pointer(srtLatency))
	defer C.free(unsafe.Pointer(srtPktSize))
	defer C.free(unsafe.Pointer(srtStreamID))
	defer C.free(unsafe.Pointer(srtPassphrase))
	defer C.free(unsafe.Pointer(srtPBKeyLen))
	defer C.free(unsafe.Pointer(srtHost))
	defer C.free(unsafe.Pointer(srtPort))

	rewriteFPS := C.double(timestampRewriteFPSForRequest(req))
	rewriteWallclock := C.int(0)
	if wallclockTimestampsForRequest(req) {
		rewriteWallclock = 1
	}
	copyAudio := C.int(0)
	if copyAudioForRequest(req) {
		copyAudio = 1
	}
	if normalizePublishTransport(req.Transport, req.PublishURL) == "srt" {
		if err := serializeNativeSRTOpen(ctx); err != nil {
			return err
		}
	}
	ret := C.sesame_native_open(native, inputURL, outputURL, transport, rewriteFPS, rewriteWallclock, copyAudio, srtMode, srtTranstype, srtLatency, srtPktSize, srtStreamID, srtPassphrase, srtPBKeyLen, srtHost, srtPort)
	if ret < 0 {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		err := nativeAVError(native, "open", ret)
		req.emitStats(MediaStats{
			Connected:      false,
			LastProgressAt: nowUTC(),
			LastMessage:    "open_failed",
			LastError:      err.Error(),
			LastErrorClass: classifyMediaErrorText(err.Error()),
		})
		return err
	}

	req.emitStats(MediaStats{
		Connected:      true,
		LastProgressAt: nowUTC(),
		LastMessage:    "native_started",
	})

	lastEmit := time.Now()
	for {
		ret = C.sesame_native_step(native)
		stats := nativeStats(native)
		if ret < 0 {
			if ctx.Err() != nil {
				return ctx.Err()
			}
			err := nativeAVError(native, "step", ret)
			stats.Connected = false
			stats.LastProgressAt = nowUTC()
			stats.LastMessage = "native_exited"
			stats.LastError = err.Error()
			stats.LastErrorClass = classifyMediaErrorText(err.Error())
			req.emitStats(stats)
			return err
		}
		if time.Since(lastEmit) >= time.Second {
			stats.Connected = true
			if stats.LastProgressAt == "" {
				stats.LastProgressAt = nowUTC()
			}
			stats.LastMessage = "native_progress"
			req.emitStats(stats)
			lastEmit = time.Now()
		}
	}
}

func serializeNativeSRTOpen(ctx context.Context) error {
	nativeSRTOpenMu.Lock()
	defer nativeSRTOpenMu.Unlock()

	if !nativeSRTLastOpen.IsZero() {
		wait := time.Until(nativeSRTLastOpen.Add(nativeSRTOpenSpacing))
		if wait > 0 && !sleepContextDone(ctx, wait) {
			return ctx.Err()
		}
	}
	nativeSRTLastOpen = time.Now()
	return nil
}

func nativeSRTOptionsFromURL(rawURL string) nativeSRTOptions {
	parsed, err := url.Parse(rawURL)
	if err != nil || !strings.EqualFold(parsed.Scheme, "srt") {
		return nativeSRTOptions{}
	}

	query := parsed.Query()
	return nativeSRTOptions{
		host:       parsed.Hostname(),
		port:       parsed.Port(),
		mode:       firstNonEmpty(query.Get("mode"), "caller"),
		transtype:  firstNonEmpty(query.Get("transtype"), "live"),
		latency:    query.Get("latency"),
		pktSize:    query.Get("pkt_size"),
		streamID:   firstNonEmpty(query.Get("streamid"), query.Get("srt_streamid")),
		passphrase: query.Get("passphrase"),
		pbkeylen:   query.Get("pbkeylen"),
	}
}

func nativeStats(native *C.SesameNativeContext) MediaStats {
	var stats C.SesameNativeStats
	C.sesame_native_get_stats(native, &stats)
	outputTimeMs := int64(stats.out_time_ms)
	packetBytes := int64(stats.bytes)
	bitrate := 0.0
	if outputTimeMs > 0 {
		bitrate = float64(packetBytes*8) / float64(outputTimeMs)
	}
	lastPacketAt := unixMsToRFC3339(int64(stats.last_packet_unix_ms))
	lastKeyframeAt := unixMsToRFC3339(int64(stats.last_keyframe_unix_ms))
	return MediaStats{
		Connected:         true,
		LastProgressAt:    lastPacketAt,
		InputBytes:        packetBytes,
		InputBitrateKbps:  bitrate,
		OutputBytes:       packetBytes,
		OutputBitrateKbps: bitrate,
		OutputTimeMs:      outputTimeMs,
		VideoCodec:        nativeCodecName(stats.video_codec_id),
		AudioCodec:        nativeCodecName(stats.audio_codec_id),
		VideoFrames:       int64(stats.video_packets),
		PacketsTotal:      int64(stats.packets_total),
		VideoPackets:      int64(stats.video_packets),
		AudioPackets:      int64(stats.audio_packets),
		LastPacketAt:      lastPacketAt,
		LastKeyframeAt:    lastKeyframeAt,
		Speed:             0,
		LastMessage:       "native_progress",
	}
}

func nativeCodecName(codecID C.int) string {
	return strings.TrimSpace(C.GoString(C.sesame_native_codec_name(codecID)))
}

func unixMsToRFC3339(unixMs int64) string {
	if unixMs <= 0 {
		return ""
	}
	return time.UnixMilli(unixMs).UTC().Format(time.RFC3339Nano)
}

func nativeAVError(native *C.SesameNativeContext, operation string, ret C.int) error {
	if native != nil {
		detail := strings.TrimSpace(C.GoString(C.sesame_native_last_error(native)))
		if detail != "" {
			return fmt.Errorf("native_ffmpeg_%s_failed: %s", operation, detail)
		}
	}
	buf := make([]C.char, 256)
	C.sesame_native_error_string(ret, &buf[0], C.size_t(len(buf)))
	message := strings.TrimSpace(C.GoString(&buf[0]))
	if message == "" {
		message = fmt.Sprintf("ffmpeg error %d", int(ret))
	}
	return fmt.Errorf("native_ffmpeg_%s_failed: %s", operation, message)
}
