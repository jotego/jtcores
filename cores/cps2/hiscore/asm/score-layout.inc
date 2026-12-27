/* CPU and save-image constants shared by the CPS2 title patches. */
        .ifndef SCORE_NVM_BASE
        .equ    SCORE_NVM_BASE,       0x500000
        .endif
        .equ    SCORE_NVM_SETTINGS,   SCORE_NVM_BASE
        .equ    SCORE_NVM_EXTENSION,  SCORE_NVM_BASE + 0x80
        .equ    SCORE_FORMAT_VERSION, 1
        .equ    SCORE_HEADER_SIZE,    6
        .equ    SCORE_PAYLOAD_SIZE,   1912
        .equ    SCORE_MARKER,         0x77e
        .equ    SCORE_IMAGE_SIZE,     0x780
        .equ    SCORE_COMMIT_H,       0x48
        .equ    SCORE_COMMIT_S,       0x53
