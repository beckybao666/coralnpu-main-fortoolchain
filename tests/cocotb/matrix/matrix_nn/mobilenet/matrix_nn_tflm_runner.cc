#include <stdint.h>

#include <cstring>

#include "tensorflow/lite/core/c/common.h"
#include "tensorflow/lite/micro/micro_interpreter.h"
#include "tensorflow/lite/micro/micro_mutable_op_resolver.h"
#include "tensorflow/lite/micro/system_setup.h"
#include "tests/cocotb/matrix/matrix_nn/mobilenet/matrix_nn_tflm_encoding.h"
#include "tests/cocotb/matrix/matrix_nn/mobilenet/matrix_nn_tflm_kernels.h"
#include "tests/cocotb/tutorial/tfmicro/mobilenet_v1_025_224_int8_dummy.h"

namespace {

using MobilenetOpResolver = tflite::MicroMutableOpResolver<10>;
using coralnpu_v2::matrix_nn::mobilenet::Register_TRACE_AVERAGE_POOL_2D;
using coralnpu_v2::matrix_nn::mobilenet::Register_TRACE_PAD;
using coralnpu_v2::matrix_nn::mobilenet::Register_TRACE_SOFTMAX;
using coralnpu_v2::matrix_nn::mobilenet::Register_MATRIX_CONV_2D;
using coralnpu_v2::matrix_nn::mobilenet::Register_MATRIX_DEPTHWISE_CONV_2D;

TfLiteStatus RegisterOps(MobilenetOpResolver& op_resolver) {
  TF_LITE_ENSURE_STATUS(op_resolver.AddConv2D(Register_MATRIX_CONV_2D()));
  TF_LITE_ENSURE_STATUS(
      op_resolver.AddDepthwiseConv2D(Register_MATRIX_DEPTHWISE_CONV_2D()));
  TF_LITE_ENSURE_STATUS(op_resolver.AddReshape());
  TF_LITE_ENSURE_STATUS(
      op_resolver.AddAveragePool2D(Register_TRACE_AVERAGE_POOL_2D()));
  TF_LITE_ENSURE_STATUS(op_resolver.AddSoftmax(Register_TRACE_SOFTMAX()));
  TF_LITE_ENSURE_STATUS(op_resolver.AddStridedSlice());
  TF_LITE_ENSURE_STATUS(op_resolver.AddPad(Register_TRACE_PAD()));
  TF_LITE_ENSURE_STATUS(op_resolver.AddMean());
  TF_LITE_ENSURE_STATUS(op_resolver.AddShape());
  TF_LITE_ENSURE_STATUS(op_resolver.AddPack());
  return kTfLiteOk;
}

void HaltWithStatus(uint32_t status) {
  matrix_nn_tflm_status = status;
  asm volatile("ebreak\n" ::: "memory");
}

}  // namespace

extern "C" {
constexpr size_t kTensorArenaSize = 4 * 1024 * 1024;
int32_t inference_status MATRIX_NN_TFLM_COCOTB_ABI = -1;
char inference_status_message[64] MATRIX_NN_TFLM_COCOTB_ABI = {};
uint8_t inference_input[224 * 224 * 3]
    __attribute__((section(".data"), used, aligned(16)));
int8_t inference_output[5] __attribute__((section(".data"), used, aligned(16)));
uint8_t tensor_arena[kTensorArenaSize]
    __attribute__((section(".extdata"), used, aligned(16)));
}

namespace {

void SetMainStage(uint32_t stage, const char* message) {
  matrix_nn_tflm_main_stage = stage;
  matrix_nn_tflm_main_heartbeat += 1;
  std::strncpy(inference_status_message, message,
               sizeof(inference_status_message) - 1);
  inference_status_message[sizeof(inference_status_message) - 1] = '\0';
  asm volatile("" ::: "memory");
}

}  // namespace

int main() {
  matrix_nn_tflm_expected_word = MATRIX_NN_TFLM_WORD_SMOPA;
  matrix_nn_tflm_status = MATRIX_NN_TFLM_STATUS_RUNNING;
  matrix_nn_tflm_error = 0;
  matrix_nn_tflm_request_seq = 0;
  matrix_nn_tflm_ack_seq = 0;
  matrix_nn_tflm_retired_smopa = 0;
  matrix_nn_tflm_matrix_op_counter = 0;
  matrix_nn_tflm_completed_output_tiles = 0;
  matrix_nn_tflm_allocate_phase = MATRIX_NN_TFLM_ALLOC_PHASE_IDLE;
  matrix_nn_tflm_main_stage = MATRIX_NN_TFLM_MAIN_STAGE_BOOT;
  matrix_nn_tflm_main_heartbeat = 0;
  matrix_nn_tflm_prepare_counter = 0;
  matrix_nn_tflm_prepare_op_type = 0;
  matrix_nn_tflm_prepare_phase = MATRIX_NN_TFLM_PREPARE_PHASE_IDLE;
  matrix_nn_tflm_prepare_result = 0;
  matrix_nn_tflm_eval_op_type = 0;
  matrix_nn_tflm_eval_phase = MATRIX_NN_TFLM_EVAL_PHASE_IDLE;
  matrix_nn_tflm_eval_matrix_op_index = MATRIX_NN_TFLM_NO_LIMIT;
  matrix_nn_tflm_eval_tile_m = 0;
  matrix_nn_tflm_eval_tile_n = 0;
  matrix_nn_tflm_eval_k_block = 0;
  matrix_nn_tflm_eval_progress_counter = 0;
  SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_BOOT, "boot");

  const tflite::Model* model = tflite::GetModel(g_25_224_int8_dummy_model_data);
  SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_MODEL_READY, "model ready");
  MobilenetOpResolver op_resolver;
  SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_REGISTER_BEGIN, "register ops");
  if (RegisterOps(op_resolver) != kTfLiteOk) {
    inference_status = -2;
    matrix_nn_tflm_error = 0x1001;
    SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_ERROR, "op resolver failed");
    HaltWithStatus(MATRIX_NN_TFLM_STATUS_ERROR);
    return -1;
  }
  SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_REGISTER_DONE, "ops registered");

  SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_INTERPRETER_BEGIN,
               "interpreter setup");
  tflite::MicroInterpreter interpreter(model, op_resolver, tensor_arena,
                                       kTensorArenaSize);
  SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_INTERPRETER_DONE,
               "interpreter ready");
  if (matrix_nn_tflm_stop_before_allocate != 0) {
    inference_status = 0;
    SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_READY_ALLOCATE, "ready allocate");
    HaltWithStatus(MATRIX_NN_TFLM_STATUS_READY_ALLOCATE);
    return 0;
  }
  SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_ALLOCATE_BEGIN, "allocate tensors");
  matrix_nn_tflm_allocate_phase = MATRIX_NN_TFLM_ALLOC_PHASE_BEGIN;
  if (interpreter.AllocateTensors() != kTfLiteOk) {
    inference_status = -3;
    matrix_nn_tflm_error = 0x1002;
    matrix_nn_tflm_allocate_phase = MATRIX_NN_TFLM_ALLOC_PHASE_ERROR;
    SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_ERROR, "AllocateTensors failed");
    HaltWithStatus(MATRIX_NN_TFLM_STATUS_ERROR);
    return -1;
  }

  matrix_nn_tflm_allocate_phase = MATRIX_NN_TFLM_ALLOC_PHASE_DONE;
  SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_ALLOCATE_DONE, "allocated");
  if (matrix_nn_tflm_stop_after_allocate != 0) {
    inference_status = 0;
    HaltWithStatus(MATRIX_NN_TFLM_STATUS_ALLOCATED);
    return 0;
  }

  TfLiteTensor* input = interpreter.input(0);
  if (input == nullptr) {
    inference_status = -4;
    matrix_nn_tflm_error = 0x1003;
    SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_ERROR, "input tensor missing");
    HaltWithStatus(MATRIX_NN_TFLM_STATUS_ERROR);
    return -1;
  }
  SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_INPUT_COPY_BEGIN, "input copy");
  std::memcpy(input->data.data, inference_input, input->bytes);
  SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_INPUT_COPY_DONE, "input copied");

  SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_INVOKE_BEGIN, "invoke");
  if (interpreter.Invoke() != kTfLiteOk) {
    inference_status = -5;
    if (matrix_nn_tflm_status != MATRIX_NN_TFLM_STATUS_LIMIT_STOP) {
      matrix_nn_tflm_status = MATRIX_NN_TFLM_STATUS_ERROR;
      SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_ERROR, "Invoke failed");
    }
    HaltWithStatus(matrix_nn_tflm_status);
    return -1;
  }
  SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_INVOKE_DONE, "invoke done");

  TfLiteTensor* output = interpreter.output(0);
  if (output == nullptr) {
    inference_status = -6;
    matrix_nn_tflm_error = 0x1004;
    SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_ERROR, "output tensor missing");
    HaltWithStatus(MATRIX_NN_TFLM_STATUS_ERROR);
    return -1;
  }
  SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_OUTPUT_COPY_BEGIN, "output copy");
  std::memcpy(inference_output, output->data.data, 5);
  inference_status = 0;
  SetMainStage(MATRIX_NN_TFLM_MAIN_STAGE_DONE, "Invoke successful");
  HaltWithStatus(MATRIX_NN_TFLM_STATUS_DONE);
  return 0;
}
