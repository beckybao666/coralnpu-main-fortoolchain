#ifndef TESTS_COCOTB_MATRIX_MATRIX_NN_MOBILENET_MATRIX_NN_TFLM_ENCODING_H_
#define TESTS_COCOTB_MATRIX_MATRIX_NN_MOBILENET_MATRIX_NN_TFLM_ENCODING_H_

#include <stdint.h>

#define MATRIX_NN_TFLM_ABI_VERSION 1u
#define MATRIX_NN_TFLM_WORD_SMOPA 0x162F462Bu
#define MATRIX_NN_TFLM_WORD_ZERO_TILES 0x7600002Bu

#define MATRIX_NN_TFLM_OP_CONV_2D 1u
#define MATRIX_NN_TFLM_OP_DEPTHWISE_CONV_2D 2u
#define MATRIX_NN_TFLM_OP_RESHAPE 3u
#define MATRIX_NN_TFLM_OP_AVERAGE_POOL_2D 4u
#define MATRIX_NN_TFLM_OP_SOFTMAX 5u
#define MATRIX_NN_TFLM_OP_STRIDED_SLICE 6u
#define MATRIX_NN_TFLM_OP_PAD 7u
#define MATRIX_NN_TFLM_OP_MEAN 8u
#define MATRIX_NN_TFLM_OP_SHAPE 9u
#define MATRIX_NN_TFLM_OP_PACK 10u

#define MATRIX_NN_TFLM_REQ_NONE 0u
#define MATRIX_NN_TFLM_REQ_PRELOAD_OPERANDS 1u
#define MATRIX_NN_TFLM_REQ_DUMP_RAW_TILE 2u

#define MATRIX_NN_TFLM_STATUS_BOOT 0x4D540000u
#define MATRIX_NN_TFLM_STATUS_READY_ALLOCATE 0x4D540008u
#define MATRIX_NN_TFLM_STATUS_ALLOCATED 0x4D540010u
#define MATRIX_NN_TFLM_STATUS_RUNNING 0x4D541000u
#define MATRIX_NN_TFLM_STATUS_WAIT_HOST 0x4D541100u
#define MATRIX_NN_TFLM_STATUS_LIMIT_STOP 0x4D542100u
#define MATRIX_NN_TFLM_STATUS_DONE 0x4D542000u
#define MATRIX_NN_TFLM_STATUS_ERROR 0x4D54DEADu

#define MATRIX_NN_TFLM_ALLOC_PHASE_IDLE 0u
#define MATRIX_NN_TFLM_ALLOC_PHASE_BEGIN 1u
#define MATRIX_NN_TFLM_ALLOC_PHASE_DONE 2u
#define MATRIX_NN_TFLM_ALLOC_PHASE_ERROR 3u

#define MATRIX_NN_TFLM_MAIN_STAGE_BOOT 1u
#define MATRIX_NN_TFLM_MAIN_STAGE_MODEL_READY 2u
#define MATRIX_NN_TFLM_MAIN_STAGE_REGISTER_BEGIN 3u
#define MATRIX_NN_TFLM_MAIN_STAGE_REGISTER_DONE 4u
#define MATRIX_NN_TFLM_MAIN_STAGE_INTERPRETER_BEGIN 5u
#define MATRIX_NN_TFLM_MAIN_STAGE_INTERPRETER_DONE 6u
#define MATRIX_NN_TFLM_MAIN_STAGE_READY_ALLOCATE 7u
#define MATRIX_NN_TFLM_MAIN_STAGE_ALLOCATE_BEGIN 8u
#define MATRIX_NN_TFLM_MAIN_STAGE_ALLOCATE_DONE 9u
#define MATRIX_NN_TFLM_MAIN_STAGE_INPUT_COPY_BEGIN 10u
#define MATRIX_NN_TFLM_MAIN_STAGE_INPUT_COPY_DONE 11u
#define MATRIX_NN_TFLM_MAIN_STAGE_INVOKE_BEGIN 12u
#define MATRIX_NN_TFLM_MAIN_STAGE_INVOKE_DONE 13u
#define MATRIX_NN_TFLM_MAIN_STAGE_OUTPUT_COPY_BEGIN 14u
#define MATRIX_NN_TFLM_MAIN_STAGE_DONE 15u
#define MATRIX_NN_TFLM_MAIN_STAGE_ERROR 0xdeadu

#define MATRIX_NN_TFLM_PREPARE_PHASE_IDLE 0u
#define MATRIX_NN_TFLM_PREPARE_PHASE_BEGIN 1u
#define MATRIX_NN_TFLM_PREPARE_PHASE_DONE 2u
#define MATRIX_NN_TFLM_PREPARE_PHASE_ERROR 3u

#define MATRIX_NN_TFLM_EVAL_PHASE_IDLE 0u
#define MATRIX_NN_TFLM_EVAL_PHASE_BEGIN 1u
#define MATRIX_NN_TFLM_EVAL_PHASE_BUILD_PARAMS 2u
#define MATRIX_NN_TFLM_EVAL_PHASE_PRELOAD_REQUEST 3u
#define MATRIX_NN_TFLM_EVAL_PHASE_WAIT_HOST 4u
#define MATRIX_NN_TFLM_EVAL_PHASE_SMOPA 5u
#define MATRIX_NN_TFLM_EVAL_PHASE_DUMP_REQUEST 6u
#define MATRIX_NN_TFLM_EVAL_PHASE_POSTPROCESS 7u
#define MATRIX_NN_TFLM_EVAL_PHASE_DONE 8u
#define MATRIX_NN_TFLM_EVAL_PHASE_ERROR 9u
#define MATRIX_NN_TFLM_EVAL_PHASE_ZERO_TILE 10u

#define MATRIX_NN_TFLM_NO_LIMIT 0xffffffffu
#define MATRIX_NN_TFLM_RAW_TILE_WORDS 256u

#define MATRIX_NN_TFLM_COCOTB_ABI __attribute__((section(".data"), used, aligned(4)))
#define MATRIX_NN_TFLM_ALIGNED_BUFFER __attribute__((section(".data"), used, aligned(32)))

struct MatrixNnTflmHostRequest {
  uint32_t abi_version;
  uint32_t seq;
  uint32_t kind;
  uint32_t op_type;
  uint32_t matrix_op_index;
  uint32_t tile_m;
  uint32_t tile_n;
  uint32_t k_block;
  uint32_t k_blocks;
  uint32_t m;
  uint32_t n;
  uint32_t k;
  uint32_t m_valid;
  uint32_t n_valid;
  uint32_t k_valid;
  uint32_t input_addr;
  uint32_t filter_addr;
  uint32_t bias_addr;
  uint32_t output_addr;
  uint32_t raw_addr;
  uint32_t input_h;
  uint32_t input_w;
  uint32_t input_c;
  uint32_t output_h;
  uint32_t output_w;
  uint32_t output_c;
  uint32_t filter_h;
  uint32_t filter_w;
  uint32_t stride_h;
  uint32_t stride_w;
  uint32_t dilation_h;
  uint32_t dilation_w;
  uint32_t pad_h;
  uint32_t pad_w;
  int32_t input_offset;
  int32_t weights_offset;
  int32_t output_offset;
  int32_t activation_min;
  int32_t activation_max;
  uint32_t output_multiplier_addr;
  uint32_t output_shift_addr;
};

extern "C" {
extern MatrixNnTflmHostRequest matrix_nn_tflm_request;
extern volatile uint32_t matrix_nn_tflm_request_seq;
extern volatile uint32_t matrix_nn_tflm_ack_seq;
extern volatile uint32_t matrix_nn_tflm_status;
extern volatile uint32_t matrix_nn_tflm_error;
extern volatile uint32_t matrix_nn_tflm_expected_word;
extern volatile uint32_t matrix_nn_tflm_retired_smopa;
extern volatile uint32_t matrix_nn_tflm_matrix_op_counter;
extern volatile uint32_t matrix_nn_tflm_completed_output_tiles;
extern volatile uint32_t matrix_nn_tflm_stop_before_allocate;
extern volatile uint32_t matrix_nn_tflm_stop_after_allocate;
extern volatile uint32_t matrix_nn_tflm_stop_after_matrix_ops;
extern volatile uint32_t matrix_nn_tflm_stop_after_output_tiles;
extern volatile uint32_t matrix_nn_tflm_allocate_phase;
extern volatile uint32_t matrix_nn_tflm_main_stage;
extern volatile uint32_t matrix_nn_tflm_main_heartbeat;
extern volatile uint32_t matrix_nn_tflm_prepare_counter;
extern volatile uint32_t matrix_nn_tflm_prepare_op_type;
extern volatile uint32_t matrix_nn_tflm_prepare_phase;
extern volatile uint32_t matrix_nn_tflm_prepare_result;
extern volatile uint32_t matrix_nn_tflm_eval_op_type;
extern volatile uint32_t matrix_nn_tflm_eval_phase;
extern volatile uint32_t matrix_nn_tflm_eval_matrix_op_index;
extern volatile uint32_t matrix_nn_tflm_eval_tile_m;
extern volatile uint32_t matrix_nn_tflm_eval_tile_n;
extern volatile uint32_t matrix_nn_tflm_eval_k_block;
extern volatile uint32_t matrix_nn_tflm_eval_progress_counter;
extern int32_t matrix_nn_tflm_raw_tile[MATRIX_NN_TFLM_RAW_TILE_WORDS];
}

#endif  // TESTS_COCOTB_MATRIX_MATRIX_NN_MOBILENET_MATRIX_NN_TFLM_ENCODING_H_
