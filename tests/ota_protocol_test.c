#include <assert.h>
#include <stdio.h>
#include <string.h>

#include "../firmware/esp32c3/components/ota_manager/include/ota_protocol.h"

int main(void) {
    uint8_t buf[128];
    uint8_t payload[4] = {0x11, 0x22, 0x33, 0x44};

    size_t ctrl_len = ota_encode_ctrl_frame(OTA_OP_BEGIN, 7, payload, 4, buf, sizeof(buf));
    assert(ctrl_len == OTA_CTRL_HEADER_SIZE + 4 + OTA_CRC_SIZE);

    ota_ctrl_frame_t cf;
    assert(ota_decode_ctrl_frame(buf, ctrl_len, &cf));
    assert(cf.opcode == OTA_OP_BEGIN);
    assert(cf.seq == 7);
    assert(cf.len == 4);
    assert(memcmp(cf.payload, payload, 4) == 0);

    /* Corrupt a byte and verify CRC rejection */
    buf[OTA_CTRL_HEADER_SIZE] ^= 0xFF;
    assert(!ota_decode_ctrl_frame(buf, ctrl_len, &cf));

    uint8_t data_chunk[16];
    for (int i = 0; i < 16; ++i) data_chunk[i] = (uint8_t)(i + 1);
    size_t data_len = ota_encode_data_frame(3, 480, data_chunk, 16, buf, sizeof(buf));
    assert(data_len == OTA_DATA_HEADER_SIZE + 16 + OTA_CRC_SIZE);

    ota_data_frame_t df;
    assert(ota_decode_data_frame(buf, data_len, &df));
    assert(df.seq == 3);
    assert(df.offset == 480);
    assert(df.len == 16);
    assert(memcmp(df.data, data_chunk, 16) == 0);

    buf[OTA_DATA_HEADER_SIZE + 2] ^= 0x01;
    assert(!ota_decode_data_frame(buf, data_len, &df));

    printf("ota_protocol_test: all assertions passed\n");
    return 0;
}
