#include "identity.h"
#include "esp_mac.h"
#include "mbedtls/sha256.h"

bool read_device_id(char id[17]) {
    unsigned char mac[6], hash[32];
    static const char hex[] = "0123456789ABCDEF";
    if (!id || esp_efuse_mac_get_default(mac) != ESP_OK ||
        mbedtls_sha256(mac,sizeof mac,hash,0) != 0) return false;
    for (unsigned i = 0; i < 8; ++i) {
        id[2*i] = hex[hash[i] >> 4];
        id[2*i+1] = hex[hash[i] & 15];
    }
    id[16] = 0;
    return true;
}
