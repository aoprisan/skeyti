/* A plugin for Mosquitto 2.0 that lets in who proves with SCRAM-SHA-256 (RFC 5802, RFC 7677) that they are USER
 * with PASSWORD. For interop/scram.sh only: one user, and no care taken to hide how long anything takes.
 * OpenSSL does the cryptography, so ours is checked against somebody else's. With the option `sign false` it
 * plays a server that does not know the password: it lets everybody in with a signature that is wrong. */
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <mosquitto.h>
#include <mosquitto_broker.h>
#include <mosquitto_plugin.h>
#include <openssl/evp.h>
#include <openssl/hmac.h>
#include <openssl/rand.h>

#define METHOD "SCRAM-SHA-256"
#define HASH 32
#define LINE 512

struct login {
	struct mosquitto *client;
	char bare[LINE], first[LINE], nonce[LINE];
	struct login *next;
};

static struct login *logins;
static mosquitto_plugin_id_t *me;
static char user[128], password[128];
static unsigned char salt[16];
static int rounds = 4096;
static bool honest = true;

static void hmac(const unsigned char *key, const char *data, size_t len, unsigned char *out)
{
	unsigned int n = HASH;
	HMAC(EVP_sha256(), key, HASH, (const unsigned char *)data, len, out, &n);
}

/* A copy of `text` that the broker frees. */
static int reply(struct mosquitto_evt_extended_auth *e, const char *text, int code)
{
	e->data_out_len = (uint16_t)strlen(text);
	e->data_out = mosquitto_malloc(e->data_out_len);
	if(e->data_out == NULL) return MOSQ_ERR_NOMEM;
	memcpy(e->data_out, text, e->data_out_len);
	return code;
}

static bool take(const struct mosquitto_evt_extended_auth *e, char *line)
{
	if(e->data_in == NULL || e->data_in_len >= LINE || memchr(e->data_in, 0, e->data_in_len)) return false;
	memcpy(line, e->data_in, e->data_in_len);
	line[e->data_in_len] = 0;
	return true;
}

static struct login *login_of(struct mosquitto *client, bool make)
{
	struct login *l;
	for(l = logins; l; l = l->next) if(l->client == client) return l;
	if(!make || (l = mosquitto_calloc(1, sizeof *l)) == NULL) return NULL;
	l->client = client;
	l->next = logins;
	logins = l;
	return l;
}

static int on_start(int event, void *data, void *unused)
{
	struct mosquitto_evt_extended_auth *e = data;
	char line[LINE], want[LINE], text[3 * LINE], salt64[32], own64[32];
	unsigned char own[12];
	struct login *l;
	(void)event; (void)unused;

	if(strcmp(e->auth_method, METHOD)) return MOSQ_ERR_NOT_SUPPORTED;
	snprintf(want, sizeof want, "n,,n=%s,r=", user);
	if(!take(e, line) || strncmp(line, want, strlen(want)) || line[strlen(want)] == 0) return MOSQ_ERR_AUTH;
	if((l = login_of(e->client, true)) == NULL) return MOSQ_ERR_NOMEM;
	if(RAND_bytes(own, sizeof own) != 1) return MOSQ_ERR_UNKNOWN;
	EVP_EncodeBlock((unsigned char *)own64, own, sizeof own);
	EVP_EncodeBlock((unsigned char *)salt64, salt, sizeof salt);
	snprintf(l->bare, sizeof l->bare, "%s", line + 3);
	if(snprintf(text, sizeof text, "%s%s", line + strlen(want), own64) >= LINE) return MOSQ_ERR_AUTH;
	snprintf(l->nonce, sizeof l->nonce, "%.*s", LINE - 1, text);
	if(snprintf(text, sizeof text, "r=%s,s=%s,i=%d", l->nonce, salt64, rounds) >= LINE) return MOSQ_ERR_AUTH;
	snprintf(l->first, sizeof l->first, "%.*s", LINE - 1, text);
	return reply(e, l->first, MOSQ_ERR_AUTH_CONTINUE);
}

static int on_continue(int event, void *data, void *unused)
{
	struct mosquitto_evt_extended_auth *e = data;
	char line[LINE], want[2 * LINE], all[4 * LINE], out64[64], text[80];
	unsigned char salted[HASH], client[HASH], stored[HASH], mask[HASH], server[HASH], proof[48];
	struct login *l = login_of(e->client, false);
	size_t n;
	(void)event; (void)unused;

	if(l == NULL || !take(e, line)) return MOSQ_ERR_AUTH;
	snprintf(want, sizeof want, "c=biws,r=%s", l->nonce);
	n = strlen(want);
	if(strncmp(line, want, n) || strncmp(line + n, ",p=", 3) || strlen(line + n + 3) != 44) return MOSQ_ERR_AUTH;
	if(EVP_DecodeBlock(proof, (unsigned char *)line + n + 3, 44) != 33) return MOSQ_ERR_AUTH;
	PKCS5_PBKDF2_HMAC(password, (int)strlen(password), salt, sizeof salt, rounds, EVP_sha256(), HASH, salted);
	snprintf(all, sizeof all, "%s,%s,%s", l->bare, l->first, want);
	hmac(salted, "Client Key", 10, client);
	EVP_Digest(client, HASH, stored, NULL, EVP_sha256(), NULL);
	hmac(stored, all, strlen(all), mask);
	for(int i = 0; i < HASH; i++) proof[i] ^= mask[i];
	EVP_Digest(proof, HASH, client, NULL, EVP_sha256(), NULL);
	if(honest && memcmp(client, stored, HASH)) return MOSQ_ERR_AUTH;
	hmac(salted, "Server Key", 10, server);
	if(!honest) server[0] ^= 1;
	hmac(server, all, strlen(all), mask);
	EVP_EncodeBlock((unsigned char *)out64, mask, HASH);
	snprintf(text, sizeof text, "v=%s", out64);
	mosquitto_log_printf(MOSQ_LOG_NOTICE, "scram: %s is in", mosquitto_client_id(e->client));
	return reply(e, text, MOSQ_ERR_SUCCESS);
}

static int on_disconnect(int event, void *data, void *unused)
{
	struct mosquitto_evt_disconnect *e = data;
	(void)event; (void)unused;
	for(struct login **p = &logins; *p; p = &(*p)->next){
		if((*p)->client == e->client){
			struct login *gone = *p;
			*p = gone->next;
			mosquitto_free(gone);
			break;
		}
	}
	return MOSQ_ERR_SUCCESS;
}

int mosquitto_plugin_version(int count, const int *versions)
{
	for(int i = 0; i < count; i++) if(versions[i] == 5) return 5;
	return -1;
}

int mosquitto_plugin_init(mosquitto_plugin_id_t *id, void **unused, struct mosquitto_opt *options, int count)
{
	(void)unused;
	me = id;
	for(int i = 0; i < count; i++){
		if(!strcmp(options[i].key, "user")) snprintf(user, sizeof user, "%s", options[i].value);
		if(!strcmp(options[i].key, "password")) snprintf(password, sizeof password, "%s", options[i].value);
		if(!strcmp(options[i].key, "rounds")) rounds = atoi(options[i].value);
		if(!strcmp(options[i].key, "sign")) honest = strcmp(options[i].value, "false") != 0;
	}
	if(user[0] == 0 || password[0] == 0 || RAND_bytes(salt, sizeof salt) != 1) return MOSQ_ERR_INVAL;
	if(mosquitto_callback_register(me, MOSQ_EVT_EXT_AUTH_START, on_start, NULL, NULL)) return MOSQ_ERR_UNKNOWN;
	if(mosquitto_callback_register(me, MOSQ_EVT_EXT_AUTH_CONTINUE, on_continue, NULL, NULL)) return MOSQ_ERR_UNKNOWN;
	return mosquitto_callback_register(me, MOSQ_EVT_DISCONNECT, on_disconnect, NULL, NULL);
}

int mosquitto_plugin_cleanup(void *unused, struct mosquitto_opt *options, int count)
{
	(void)unused; (void)options; (void)count;
	return MOSQ_ERR_SUCCESS;
}
