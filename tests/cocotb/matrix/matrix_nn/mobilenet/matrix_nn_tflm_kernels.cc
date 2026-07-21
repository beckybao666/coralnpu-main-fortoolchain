#include "tests/cocotb/matrix/matrix_nn/mobilenet/matrix_nn_tflm_kernels.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>

#include "tensorflow/lite/kernels/internal/common.h"
#include "tensorflow/lite/kernels/kernel_util.h"
#include "tensorflow/lite/micro/kernels/conv.h"
#include "tensorflow/lite/micro/kernels/depthwise_conv.h"
#include "tensorflow/lite/micro/kernels/kernel_util.h"
#include "tests/cocotb/matrix/matrix_nn/mobilenet/matrix_nn_tflm_encoding.h"

extern "C" {
MatrixNnTflmHostRequest matrix_nn_tflm_request MATRIX_NN_TFLM_COCOTB_ABI = {};
volatile uint32_t matrix_nn_tflm_request_seq MATRIX_NN_TFLM_COCOTB_ABI = 0;
volatile uint32_t matrix_nn_tflm_ack_seq MATRIX_NN_TFLM_COCOTB_ABI = 0;
volatile uint32_t matrix_nn_tflm_status MATRIX_NN_TFLM_COCOTB_ABI =
    MATRIX_NN_TFLM_STATUS_BOOT;
volatile uint32_t matrix_nn_tflm_error MATRIX_NN_TFLM_COCOTB_ABI = 0;
volatile uint32_t matrix_nn_tflm_expected_word MATRIX_NN_TFLM_COCOTB_ABI =
    MATRIX_NN_TFLM_WORD_SMOPA;
volatile uint32_t matrix_nn_tflm_retired_smopa MATRIX_NN_TFLM_COCOTB_ABI = 0;
volatile uint32_t matrix_nn_tflm_matrix_op_counter MATRIX_NN_TFLM_COCOTB_ABI =
    0;
volatile uint32_t matrix_nn_tflm_completed_output_tiles
    MATRIX_NN_TFLM_COCOTB_ABI = 0;
volatile uint32_t matrix_nn_tflm_stop_before_allocate
    MATRIX_NN_TFLM_COCOTB_ABI = 0;
volatile uint32_t matrix_nn_tflm_stop_after_allocate
    MATRIX_NN_TFLM_COCOTB_ABI = 0;
volatile uint32_t matrix_nn_tflm_stop_after_matrix_ops
    MATRIX_NN_TFLM_COCOTB_ABI = MATRIX_NN_TFLM_NO_LIMIT;
volatile uint32_t matrix_nn_tflm_stop_after_output_tiles
    MATRIX_NN_TFLM_COCOTB_ABI = MATRIX_NN_TFLM_NO_LIMIT;
volatile uint32_t matrix_nn_tflm_allocate_phase MATRIX_NN_TFLM_COCOTB_ABI =
    MATRIX_NN_TFLM_ALLOC_PHASE_IDLE;
volatile uint32_t matrix_nn_tflm_main_stage MATRIX_NN_TFLM_COCOTB_ABI =
    MATRIX_NN_TFLM_MAIN_STAGE_BOOT;
volatile uint32_t matrix_nn_tflm_main_heartbeat MATRIX_NN_TFLM_COCOTB_ABI = 0;
volatile uint32_t matrix_nn_tflm_prepare_counter MATRIX_NN_TFLM_COCOTB_ABI =
    0;
volatile uint32_t matrix_nn_tflm_prepare_op_type MATRIX_NN_TFLM_COCOTB_ABI =
    0;
volatile uint32_t matrix_nn_tflm_prepare_phase MATRIX_NN_TFLM_COCOTB_ABI =
    MATRIX_NN_TFLM_PREPARE_PHASE_IDLE;
volatile uint32_t matrix_nn_tflm_prepare_result MATRIX_NN_TFLM_COCOTB_ABI =
    0;
volatile uint32_t matrix_nn_tflm_eval_op_type MATRIX_NN_TFLM_COCOTB_ABI = 0;
volatile uint32_t matrix_nn_tflm_eval_phase MATRIX_NN_TFLM_COCOTB_ABI =
    MATRIX_NN_TFLM_EVAL_PHASE_IDLE;
volatile uint32_t matrix_nn_tflm_eval_matrix_op_index
    MATRIX_NN_TFLM_COCOTB_ABI = MATRIX_NN_TFLM_NO_LIMIT;
volatile uint32_t matrix_nn_tflm_eval_tile_m MATRIX_NN_TFLM_COCOTB_ABI = 0;
volatile uint32_t matrix_nn_tflm_eval_tile_n MATRIX_NN_TFLM_COCOTB_ABI = 0;
volatile uint32_t matrix_nn_tflm_eval_k_block MATRIX_NN_TFLM_COCOTB_ABI = 0;
volatile uint32_t matrix_nn_tflm_eval_progress_counter
    MATRIX_NN_TFLM_COCOTB_ABI = 0;
int32_t matrix_nn_tflm_raw_tile[MATRIX_NN_TFLM_RAW_TILE_WORDS]
    MATRIX_NN_TFLM_ALIGNED_BUFFER = {};
}

namespace coralnpu_v2::matrix_nn::mobilenet {
namespace {

using tflite::ConvParams;
using tflite::DepthwiseParams;
using tflite::NumInputs;
using tflite::RuntimeShape;
using tflite::micro::GetEvalInput;
using tflite::micro::GetEvalOutput;
using tflite::micro::GetOptionalTensorData;
using tflite::micro::GetTensorData;
using tflite::micro::GetTensorShape;

constexpr int kTileM = 16;
constexpr int kTileN = 16;
constexpr int kBlockK = 4;
constexpr int kMaxOutputChannels = 2048;
constexpr int kInt8Min = -128;
constexpr int kInt8Max = 127;

int32_t matrix_nn_tflm_output_multiplier[kMaxOutputChannels]
    MATRIX_NN_TFLM_ALIGNED_BUFFER = {};
int32_t matrix_nn_tflm_output_shift[kMaxOutputChannels]
    MATRIX_NN_TFLM_ALIGNED_BUFFER = {};

static inline uint32_t PtrAddr(const void* ptr) {
  return static_cast<uint32_t>(reinterpret_cast<uintptr_t>(ptr));
}

static inline uint32_t CeilDiv(uint32_t x, uint32_t y) {
  return (x + y - 1) / y;
}

static inline int32_t ClampInt32(int32_t value, int32_t lo, int32_t hi) {
  return std::min(std::max(value, lo), hi);
}

static bool GetAffineScaleAndZeroPoint(const TfLiteTensor* tensor,
                                       int channel, double* scale,
                                       int32_t* zero_point) {
  if (tensor->quantization.type != kTfLiteAffineQuantization ||
      tensor->quantization.params == nullptr) {
    return false;
  }
  const auto* quantization = static_cast<const TfLiteAffineQuantization*>(
      tensor->quantization.params);
  if (quantization->scale == nullptr || quantization->scale->size <= 0) {
    return false;
  }
  const int scale_index =
      quantization->scale->size == 1 ? 0 : static_cast<int>(channel);
  if (scale_index < 0 || scale_index >= quantization->scale->size) {
    return false;
  }
  *scale = quantization->scale->data[scale_index];
  *zero_point = 0;
  if (quantization->zero_point != nullptr &&
      quantization->zero_point->size > 0) {
    const int zero_point_index =
        quantization->zero_point->size == 1 ? 0 : static_cast<int>(channel);
    if (zero_point_index < 0 ||
        zero_point_index >= quantization->zero_point->size) {
      return false;
    }
    *zero_point = quantization->zero_point->data[zero_point_index];
  }
  return *scale > 0.0;
}

static void QuantizeMultiplierForRequant(double real_multiplier,
                                         int32_t* quantized_multiplier,
                                         int32_t* shift) {
  if (real_multiplier == 0.0) {
    *quantized_multiplier = 0;
    *shift = 0;
    return;
  }

  int exponent = 0;
  const double significand = std::frexp(real_multiplier, &exponent);
  int64_t q_fixed =
      static_cast<int64_t>(std::round(significand * (1ll << 31)));
  if (q_fixed == (1ll << 31)) {
    q_fixed /= 2;
    ++exponent;
  }
  if (exponent < -31) {
    q_fixed = 0;
    exponent = 0;
  }
  *quantized_multiplier = static_cast<int32_t>(q_fixed);
  *shift = exponent;
}

static int32_t QuantizeInt8Value(double value, double scale,
                                 int32_t zero_point) {
  const int32_t quantized =
      static_cast<int32_t>(std::round(value / scale)) + zero_point;
  return ClampInt32(quantized, kInt8Min, kInt8Max);
}

static bool CalculateActivationRange(TfLiteFusedActivation activation,
                                     double output_scale,
                                     int32_t output_zero_point,
                                     int32_t* activation_min,
                                     int32_t* activation_max) {
  *activation_min = kInt8Min;
  *activation_max = kInt8Max;
  switch (activation) {
    case kTfLiteActNone:
      return true;
    case kTfLiteActRelu:
      *activation_min =
          std::max<int32_t>(kInt8Min, output_zero_point);
      return true;
    case kTfLiteActRelu6:
      *activation_min =
          std::max<int32_t>(kInt8Min, output_zero_point);
      *activation_max =
          QuantizeInt8Value(6.0, output_scale, output_zero_point);
      return true;
    case kTfLiteActReluN1To1:
      *activation_min =
          QuantizeInt8Value(-1.0, output_scale, output_zero_point);
      *activation_max =
          QuantizeInt8Value(1.0, output_scale, output_zero_point);
      return true;
    default:
      return false;
  }
}

static int CalculatePadding(TfLitePadding padding, int input_size,
                            int filter_size, int stride, int dilation,
                            int output_size) {
  if (padding != kTfLitePaddingSame) {
    return 0;
  }
  const int effective_filter_size = (filter_size - 1) * dilation + 1;
  const int total_padding = std::max(
      0, (output_size - 1) * stride + effective_filter_size - input_size);
  return total_padding / 2;
}

static bool BuildConvParams(const TfLiteConvParams& params,
                            const TfLiteTensor* input,
                            const RuntimeShape& input_shape,
                            const TfLiteTensor* filter,
                            const RuntimeShape& filter_shape,
                            const TfLiteTensor* output,
                            const RuntimeShape& output_shape, uint32_t n,
                            ConvParams* qparams, int32_t* multiplier,
                            int32_t* shift) {
  double input_scale = 0.0;
  double output_scale = 0.0;
  int32_t input_zero_point = 0;
  int32_t output_zero_point = 0;
  if (!GetAffineScaleAndZeroPoint(input, 0, &input_scale, &input_zero_point) ||
      !GetAffineScaleAndZeroPoint(output, 0, &output_scale,
                                  &output_zero_point)) {
    return false;
  }

  int32_t first_filter_zero_point = 0;
  for (uint32_t channel = 0; channel < n; ++channel) {
    double filter_scale = 0.0;
    int32_t filter_zero_point = 0;
    if (!GetAffineScaleAndZeroPoint(filter, channel, &filter_scale,
                                    &filter_zero_point)) {
      return false;
    }
    if (channel == 0) {
      first_filter_zero_point = filter_zero_point;
    } else if (filter_zero_point != first_filter_zero_point) {
      return false;
    }
    QuantizeMultiplierForRequant(
        input_scale * filter_scale / output_scale, &multiplier[channel],
        &shift[channel]);
  }

  *qparams = {};
  qparams->input_offset = -input_zero_point;
  qparams->weights_offset = -first_filter_zero_point;
  qparams->output_offset = output_zero_point;
  qparams->stride_height = params.stride_height;
  qparams->stride_width = params.stride_width;
  qparams->dilation_height_factor = params.dilation_height_factor;
  qparams->dilation_width_factor = params.dilation_width_factor;
  qparams->padding_values.height =
      CalculatePadding(params.padding, input_shape.Dims(1),
                       filter_shape.Dims(1), params.stride_height,
                       params.dilation_height_factor, output_shape.Dims(1));
  qparams->padding_values.width =
      CalculatePadding(params.padding, input_shape.Dims(2),
                       filter_shape.Dims(2), params.stride_width,
                       params.dilation_width_factor, output_shape.Dims(2));
  return CalculateActivationRange(params.activation, output_scale,
                                  output_zero_point,
                                  &qparams->quantized_activation_min,
                                  &qparams->quantized_activation_max);
}

static bool BuildDepthwiseParams(const TfLiteDepthwiseConvParams& params,
                                 const TfLiteTensor* input,
                                 const RuntimeShape& input_shape,
                                 const TfLiteTensor* filter,
                                 const RuntimeShape& filter_shape,
                                 const TfLiteTensor* output,
                                 const RuntimeShape& output_shape, uint32_t n,
                                 DepthwiseParams* qparams,
                                 int32_t* multiplier, int32_t* shift) {
  double input_scale = 0.0;
  double output_scale = 0.0;
  int32_t input_zero_point = 0;
  int32_t output_zero_point = 0;
  if (!GetAffineScaleAndZeroPoint(input, 0, &input_scale, &input_zero_point) ||
      !GetAffineScaleAndZeroPoint(output, 0, &output_scale,
                                  &output_zero_point)) {
    return false;
  }

  int32_t first_filter_zero_point = 0;
  for (uint32_t channel = 0; channel < n; ++channel) {
    double filter_scale = 0.0;
    int32_t filter_zero_point = 0;
    if (!GetAffineScaleAndZeroPoint(filter, channel, &filter_scale,
                                    &filter_zero_point)) {
      return false;
    }
    if (channel == 0) {
      first_filter_zero_point = filter_zero_point;
    } else if (filter_zero_point != first_filter_zero_point) {
      return false;
    }
    QuantizeMultiplierForRequant(
        input_scale * filter_scale / output_scale, &multiplier[channel],
        &shift[channel]);
  }

  *qparams = {};
  qparams->input_offset = -input_zero_point;
  qparams->weights_offset = -first_filter_zero_point;
  qparams->output_offset = output_zero_point;
  qparams->stride_height = params.stride_height;
  qparams->stride_width = params.stride_width;
  qparams->dilation_height_factor = params.dilation_height_factor;
  qparams->dilation_width_factor = params.dilation_width_factor;
  qparams->depth_multiplier = params.depth_multiplier;
  qparams->padding_values.height =
      CalculatePadding(params.padding, input_shape.Dims(1),
                       filter_shape.Dims(1), params.stride_height,
                       params.dilation_height_factor, output_shape.Dims(1));
  qparams->padding_values.width =
      CalculatePadding(params.padding, input_shape.Dims(2),
                       filter_shape.Dims(2), params.stride_width,
                       params.dilation_width_factor, output_shape.Dims(2));
  return CalculateActivationRange(params.activation, output_scale,
                                  output_zero_point,
                                  &qparams->quantized_activation_min,
                                  &qparams->quantized_activation_max);
}

static inline int NhwcIndex(const RuntimeShape& shape, int b, int y, int x,
                            int c) {
  return ((b * shape.Dims(1) + y) * shape.Dims(2) + x) * shape.Dims(3) + c;
}

static inline int ConvFilterIndex(const RuntimeShape& shape, int oc, int ky,
                                  int kx, int ic) {
  return ((oc * shape.Dims(1) + ky) * shape.Dims(2) + kx) * shape.Dims(3) + ic;
}

static inline int DepthwiseFilterIndex(const RuntimeShape& shape, int ky,
                                       int kx, int oc) {
  return ((0 * shape.Dims(1) + ky) * shape.Dims(2) + kx) * shape.Dims(3) + oc;
}

static inline void EmitSmopa() {
  // Numeric operands are raw XIM encoding-field values.  This mnemonic must
  // assemble to MATRIX_NN_TFLM_WORD_SMOPA (0x162F462B).
  asm volatile("smopa 0, 5, 7, 2, 3\n" ::: "memory");
}

static inline void EmitZeroTiles() {
  // Deliberately use the XIM mnemonic so this normal program exercises the
  // Bazel-selected modified GAS instead of bypassing it with a raw word.
  asm volatile("zero\n" ::: "memory");
}

static inline void SetEvalProgress(uint32_t op_type, uint32_t phase,
                                   uint32_t matrix_op_index, uint32_t tile_m,
                                   uint32_t tile_n, uint32_t k_block) {
  matrix_nn_tflm_eval_op_type = op_type;
  matrix_nn_tflm_eval_phase = phase;
  matrix_nn_tflm_eval_matrix_op_index = matrix_op_index;
  matrix_nn_tflm_eval_tile_m = tile_m;
  matrix_nn_tflm_eval_tile_n = tile_n;
  matrix_nn_tflm_eval_k_block = k_block;
  matrix_nn_tflm_eval_progress_counter += 1;
  asm volatile("" ::: "memory");
}

static void PublishRequest(const MatrixNnTflmHostRequest& request) {
  matrix_nn_tflm_request = request;
  SetEvalProgress(request.op_type, MATRIX_NN_TFLM_EVAL_PHASE_WAIT_HOST,
                  request.matrix_op_index, request.tile_m, request.tile_n,
                  request.k_block);
  asm volatile("" ::: "memory");
  matrix_nn_tflm_status = MATRIX_NN_TFLM_STATUS_WAIT_HOST;
  matrix_nn_tflm_request_seq = request.seq;
  while (matrix_nn_tflm_ack_seq != request.seq) {
    asm volatile("" ::: "memory");
  }
  matrix_nn_tflm_eval_progress_counter += 1;
  matrix_nn_tflm_status = MATRIX_NN_TFLM_STATUS_RUNNING;
}

static MatrixNnTflmHostRequest BaseRequest(uint32_t kind, uint32_t op_type,
                                           uint32_t matrix_op_index,
                                           uint32_t tile_m, uint32_t tile_n,
                                           uint32_t k_block, uint32_t k_blocks,
                                           uint32_t m, uint32_t n, uint32_t k,
                                           uint32_t m_valid, uint32_t n_valid,
                                           uint32_t k_valid,
                                           const int8_t* input_data,
                                           const int8_t* filter_data,
                                           const int32_t* bias_data,
                                           int8_t* output_data,
                                           const int32_t* multiplier,
                                           const int32_t* shift) {
  MatrixNnTflmHostRequest request = {};
  request.abi_version = MATRIX_NN_TFLM_ABI_VERSION;
  request.seq = matrix_nn_tflm_request_seq + 1;
  request.kind = kind;
  request.op_type = op_type;
  request.matrix_op_index = matrix_op_index;
  request.tile_m = tile_m;
  request.tile_n = tile_n;
  request.k_block = k_block;
  request.k_blocks = k_blocks;
  request.m = m;
  request.n = n;
  request.k = k;
  request.m_valid = m_valid;
  request.n_valid = n_valid;
  request.k_valid = k_valid;
  request.input_addr = PtrAddr(input_data);
  request.filter_addr = PtrAddr(filter_data);
  request.bias_addr = PtrAddr(bias_data);
  request.output_addr = PtrAddr(output_data);
  request.raw_addr = PtrAddr(matrix_nn_tflm_raw_tile);
  request.output_multiplier_addr = PtrAddr(multiplier);
  request.output_shift_addr = PtrAddr(shift);
  return request;
}

static void MaybeStopAfterTile() {
  if (matrix_nn_tflm_stop_after_output_tiles != MATRIX_NN_TFLM_NO_LIMIT &&
      matrix_nn_tflm_completed_output_tiles >=
          matrix_nn_tflm_stop_after_output_tiles) {
    matrix_nn_tflm_status = MATRIX_NN_TFLM_STATUS_LIMIT_STOP;
    asm volatile("ebreak\n" ::: "memory");
  }
}

static void MaybeStopAfterMatrixOp() {
  if (matrix_nn_tflm_stop_after_matrix_ops != MATRIX_NN_TFLM_NO_LIMIT &&
      matrix_nn_tflm_matrix_op_counter >=
          matrix_nn_tflm_stop_after_matrix_ops) {
    matrix_nn_tflm_status = MATRIX_NN_TFLM_STATUS_LIMIT_STOP;
    asm volatile("ebreak\n" ::: "memory");
  }
}

static int8_t ConvInputValue(const int8_t* input_data,
                             const RuntimeShape& input_shape,
                             const ConvParams& params, int m_index,
                             int k_index, const RuntimeShape& filter_shape,
                             const RuntimeShape& output_shape) {
  const int out_w = output_shape.Dims(2);
  const int oh = m_index / out_w;
  const int ow = m_index % out_w;
  const int in_d = input_shape.Dims(3);
  const int f_w = filter_shape.Dims(2);
  const int ic = k_index % in_d;
  const int rem = k_index / in_d;
  const int kx = rem % f_w;
  const int ky = rem / f_w;
  const int iy = oh * params.stride_height +
                 ky * params.dilation_height_factor - params.padding_values.height;
  const int ix = ow * params.stride_width +
                 kx * params.dilation_width_factor - params.padding_values.width;
  if (iy < 0 || iy >= input_shape.Dims(1) || ix < 0 ||
      ix >= input_shape.Dims(2)) {
    return static_cast<int8_t>(-params.input_offset);
  }
  return input_data[NhwcIndex(input_shape, 0, iy, ix, ic)];
}

static int8_t DepthwiseInputValue(const int8_t* input_data,
                                  const RuntimeShape& input_shape,
                                  const DepthwiseParams& params, int m_index,
                                  int k_index,
                                  const RuntimeShape& filter_shape,
                                  const RuntimeShape& output_shape,
                                  int out_channel) {
  const int out_w = output_shape.Dims(2);
  const int oh = m_index / out_w;
  const int ow = m_index % out_w;
  const int f_w = filter_shape.Dims(2);
  const int in_channel = out_channel / params.depth_multiplier;
  const int kx = k_index % f_w;
  const int ky = k_index / f_w;
  const int iy = oh * params.stride_height +
                 ky * params.dilation_height_factor - params.padding_values.height;
  const int ix = ow * params.stride_width +
                 kx * params.dilation_width_factor - params.padding_values.width;
  if (iy < 0 || iy >= input_shape.Dims(1) || ix < 0 ||
      ix >= input_shape.Dims(2)) {
    return static_cast<int8_t>(-params.input_offset);
  }
  return input_data[NhwcIndex(input_shape, 0, iy, ix, in_channel)];
}

static int32_t ConvInputSum(const int8_t* input_data,
                            const RuntimeShape& input_shape,
                            const ConvParams& params, int m_index,
                            const RuntimeShape& filter_shape,
                            const RuntimeShape& output_shape, int k) {
  int32_t sum = 0;
  for (int kk = 0; kk < k; ++kk) {
    sum += ConvInputValue(input_data, input_shape, params, m_index, kk,
                          filter_shape, output_shape);
  }
  return sum;
}

static int32_t ConvWeightSum(const int8_t* filter_data,
                             const RuntimeShape& filter_shape, int out_channel,
                             int k) {
  int32_t sum = 0;
  const int in_d = filter_shape.Dims(3);
  const int f_w = filter_shape.Dims(2);
  for (int kk = 0; kk < k; ++kk) {
    const int ic = kk % in_d;
    const int rem = kk / in_d;
    const int kx = rem % f_w;
    const int ky = rem / f_w;
    sum += filter_data[ConvFilterIndex(filter_shape, out_channel, ky, kx, ic)];
  }
  return sum;
}

static int32_t DepthwiseInputSum(const int8_t* input_data,
                                 const RuntimeShape& input_shape,
                                 const DepthwiseParams& params, int m_index,
                                 const RuntimeShape& filter_shape,
                                 const RuntimeShape& output_shape,
                                 int out_channel, int k) {
  int32_t sum = 0;
  for (int kk = 0; kk < k; ++kk) {
    sum += DepthwiseInputValue(input_data, input_shape, params, m_index, kk,
                               filter_shape, output_shape, out_channel);
  }
  return sum;
}

static int32_t DepthwiseWeightSum(const int8_t* filter_data,
                                  const RuntimeShape& filter_shape,
                                  int out_channel, int k) {
  int32_t sum = 0;
  const int f_w = filter_shape.Dims(2);
  for (int kk = 0; kk < k; ++kk) {
    const int kx = kk % f_w;
    const int ky = kk / f_w;
    sum += filter_data[DepthwiseFilterIndex(filter_shape, ky, kx, out_channel)];
  }
  return sum;
}

static void PostprocessConvTile(const int8_t* input_data,
                                const RuntimeShape& input_shape,
                                const int8_t* filter_data,
                                const RuntimeShape& filter_shape,
                                const int32_t* bias_data,
                                const RuntimeShape& output_shape,
                                int8_t* output_data,
                                const ConvParams& params,
                                const int32_t* multiplier,
                                const int32_t* shift, uint32_t tile_m,
                                uint32_t tile_n, uint32_t m, uint32_t n,
                                uint32_t k) {
  for (int row = 0; row < kTileM; ++row) {
    const uint32_t m_index = tile_m * kTileM + row;
    if (m_index >= m) {
      continue;
    }
    const int input_sum =
        ConvInputSum(input_data, input_shape, params, m_index, filter_shape,
                     output_shape, k);
    const int oh = m_index / output_shape.Dims(2);
    const int ow = m_index % output_shape.Dims(2);
    for (int col = 0; col < kTileN; ++col) {
      const uint32_t out_channel = tile_n * kTileN + col;
      if (out_channel >= n) {
        continue;
      }
      int32_t acc = matrix_nn_tflm_raw_tile[row * kTileN + col];
      acc += params.input_offset *
             ConvWeightSum(filter_data, filter_shape, out_channel, k);
      acc += params.weights_offset * input_sum;
      acc += static_cast<int32_t>(k) * params.input_offset *
             params.weights_offset;
      if (bias_data != nullptr) {
        acc += bias_data[out_channel];
      }
      acc = tflite::MultiplyByQuantizedMultiplier(
          acc, multiplier[out_channel], shift[out_channel]);
      acc += params.output_offset;
      acc = ClampInt32(acc, params.quantized_activation_min,
                       params.quantized_activation_max);
      output_data[NhwcIndex(output_shape, 0, oh, ow, out_channel)] =
          static_cast<int8_t>(acc);
    }
  }
}

static void PostprocessDepthwiseTile(const int8_t* input_data,
                                     const RuntimeShape& input_shape,
                                     const int8_t* filter_data,
                                     const RuntimeShape& filter_shape,
                                     const int32_t* bias_data,
                                     const RuntimeShape& output_shape,
                                     int8_t* output_data,
                                     const DepthwiseParams& params,
                                     const int32_t* multiplier,
                                     const int32_t* shift, uint32_t tile_m,
                                     uint32_t out_channel, uint32_t m,
                                     uint32_t k) {
  for (int row = 0; row < kTileM; ++row) {
    const uint32_t m_index = tile_m * kTileM + row;
    if (m_index >= m) {
      continue;
    }
    const int input_sum = DepthwiseInputSum(
        input_data, input_shape, params, m_index, filter_shape, output_shape,
        out_channel, k);
    int32_t acc = matrix_nn_tflm_raw_tile[row * kTileN];
    acc += params.input_offset *
           DepthwiseWeightSum(filter_data, filter_shape, out_channel, k);
    acc += params.weights_offset * input_sum;
    acc += static_cast<int32_t>(k) * params.input_offset *
           params.weights_offset;
    if (bias_data != nullptr) {
      acc += bias_data[out_channel];
    }
    acc = tflite::MultiplyByQuantizedMultiplier(
        acc, multiplier[out_channel], shift[out_channel]);
    acc += params.output_offset;
    acc = ClampInt32(acc, params.quantized_activation_min,
                     params.quantized_activation_max);
    const int oh = m_index / output_shape.Dims(2);
    const int ow = m_index % output_shape.Dims(2);
    output_data[NhwcIndex(output_shape, 0, oh, ow, out_channel)] =
        static_cast<int8_t>(acc);
  }
}

TfLiteStatus MatrixConvEval(TfLiteContext* context, TfLiteNode* node) {
  SetEvalProgress(MATRIX_NN_TFLM_OP_CONV_2D, MATRIX_NN_TFLM_EVAL_PHASE_BEGIN,
                  matrix_nn_tflm_matrix_op_counter, 0, 0, 0);
  const auto& params =
      *(reinterpret_cast<TfLiteConvParams*>(node->builtin_data));

  const TfLiteEvalTensor* input =
      GetEvalInput(context, node, tflite::kConvInputTensor);
  const TfLiteEvalTensor* filter =
      GetEvalInput(context, node, tflite::kConvWeightsTensor);
  const TfLiteEvalTensor* bias =
      (NumInputs(node) == 3) ? GetEvalInput(context, node, tflite::kConvBiasTensor)
                             : nullptr;
  TfLiteEvalTensor* output =
      GetEvalOutput(context, node, tflite::kConvOutputTensor);
  if (input->type != kTfLiteInt8 || filter->type != kTfLiteInt8 ||
      output->type != kTfLiteInt8) {
    matrix_nn_tflm_error = 1;
    SetEvalProgress(MATRIX_NN_TFLM_OP_CONV_2D,
                    MATRIX_NN_TFLM_EVAL_PHASE_ERROR,
                    matrix_nn_tflm_matrix_op_counter, 0, 0, 0);
    return kTfLiteError;
  }

  const RuntimeShape input_shape = GetTensorShape(input);
  const RuntimeShape filter_shape = GetTensorShape(filter);
  const RuntimeShape output_shape = GetTensorShape(output);
  const uint32_t m = output_shape.Dims(1) * output_shape.Dims(2);
  const uint32_t n = output_shape.Dims(3);
  const uint32_t k = filter_shape.Dims(1) * filter_shape.Dims(2) *
                     input_shape.Dims(3);
  if (n > kMaxOutputChannels) {
    matrix_nn_tflm_error = 3;
    SetEvalProgress(MATRIX_NN_TFLM_OP_CONV_2D,
                    MATRIX_NN_TFLM_EVAL_PHASE_ERROR,
                    matrix_nn_tflm_matrix_op_counter, 0, 0, 0);
    return kTfLiteError;
  }

  SetEvalProgress(MATRIX_NN_TFLM_OP_CONV_2D,
                  MATRIX_NN_TFLM_EVAL_PHASE_BUILD_PARAMS,
                  matrix_nn_tflm_matrix_op_counter, 0, 0, 0);
  tflite::MicroContext* micro_context = tflite::GetMicroContext(context);
  TfLiteTensor* input_tensor =
      micro_context->AllocateTempInputTensor(node, tflite::kConvInputTensor);
  TfLiteTensor* filter_tensor =
      micro_context->AllocateTempInputTensor(node, tflite::kConvWeightsTensor);
  TfLiteTensor* output_tensor =
      micro_context->AllocateTempOutputTensor(node, tflite::kConvOutputTensor);
  if (input_tensor == nullptr || filter_tensor == nullptr ||
      output_tensor == nullptr) {
    matrix_nn_tflm_error = 7;
    SetEvalProgress(MATRIX_NN_TFLM_OP_CONV_2D,
                    MATRIX_NN_TFLM_EVAL_PHASE_ERROR,
                    matrix_nn_tflm_matrix_op_counter, 0, 0, 0);
    if (input_tensor != nullptr) {
      micro_context->DeallocateTempTfLiteTensor(input_tensor);
    }
    if (filter_tensor != nullptr) {
      micro_context->DeallocateTempTfLiteTensor(filter_tensor);
    }
    if (output_tensor != nullptr) {
      micro_context->DeallocateTempTfLiteTensor(output_tensor);
    }
    return kTfLiteError;
  }

  ConvParams qparams = {};
  const bool params_ok = BuildConvParams(
      params, input_tensor, input_shape, filter_tensor, filter_shape,
      output_tensor, output_shape, n, &qparams, matrix_nn_tflm_output_multiplier,
      matrix_nn_tflm_output_shift);
  micro_context->DeallocateTempTfLiteTensor(input_tensor);
  micro_context->DeallocateTempTfLiteTensor(filter_tensor);
  micro_context->DeallocateTempTfLiteTensor(output_tensor);
  if (!params_ok) {
    matrix_nn_tflm_error = 4;
    SetEvalProgress(MATRIX_NN_TFLM_OP_CONV_2D,
                    MATRIX_NN_TFLM_EVAL_PHASE_ERROR,
                    matrix_nn_tflm_matrix_op_counter, 0, 0, 0);
    return kTfLiteError;
  }

  const int8_t* input_data = GetTensorData<int8_t>(input);
  const int8_t* filter_data = GetTensorData<int8_t>(filter);
  const int32_t* bias_data = GetOptionalTensorData<int32_t>(bias);
  int8_t* output_data = GetTensorData<int8_t>(output);
  const int32_t* multiplier = matrix_nn_tflm_output_multiplier;
  const int32_t* shift = matrix_nn_tflm_output_shift;
  const uint32_t matrix_op_index = matrix_nn_tflm_matrix_op_counter++;

  const uint32_t m_tiles = CeilDiv(m, kTileM);
  const uint32_t n_tiles = CeilDiv(n, kTileN);
  const uint32_t k_blocks = CeilDiv(k, kBlockK);

  for (uint32_t tile_m = 0; tile_m < m_tiles; ++tile_m) {
    for (uint32_t tile_n = 0; tile_n < n_tiles; ++tile_n) {
      SetEvalProgress(MATRIX_NN_TFLM_OP_CONV_2D,
                      MATRIX_NN_TFLM_EVAL_PHASE_ZERO_TILE, matrix_op_index,
                      tile_m, tile_n, 0);
      EmitZeroTiles();
      for (uint32_t k_block = 0; k_block < k_blocks; ++k_block) {
        SetEvalProgress(MATRIX_NN_TFLM_OP_CONV_2D,
                        MATRIX_NN_TFLM_EVAL_PHASE_PRELOAD_REQUEST,
                        matrix_op_index, tile_m, tile_n, k_block);
        MatrixNnTflmHostRequest request = BaseRequest(
            MATRIX_NN_TFLM_REQ_PRELOAD_OPERANDS, MATRIX_NN_TFLM_OP_CONV_2D,
            matrix_op_index, tile_m, tile_n, k_block, k_blocks, m, n, k,
            std::min<uint32_t>(kTileM, m - tile_m * kTileM),
            std::min<uint32_t>(kTileN, n - tile_n * kTileN),
            std::min<uint32_t>(kBlockK, k - k_block * kBlockK), input_data,
            filter_data, bias_data, output_data, multiplier, shift);
        request.input_h = input_shape.Dims(1);
        request.input_w = input_shape.Dims(2);
        request.input_c = input_shape.Dims(3);
        request.output_h = output_shape.Dims(1);
        request.output_w = output_shape.Dims(2);
        request.output_c = output_shape.Dims(3);
        request.filter_h = filter_shape.Dims(1);
        request.filter_w = filter_shape.Dims(2);
        request.stride_h = qparams.stride_height;
        request.stride_w = qparams.stride_width;
        request.dilation_h = qparams.dilation_height_factor;
        request.dilation_w = qparams.dilation_width_factor;
        request.pad_h = qparams.padding_values.height;
        request.pad_w = qparams.padding_values.width;
        request.input_offset = qparams.input_offset;
        request.weights_offset = qparams.weights_offset;
        request.output_offset = qparams.output_offset;
        request.activation_min = qparams.quantized_activation_min;
        request.activation_max = qparams.quantized_activation_max;
        PublishRequest(request);
        SetEvalProgress(MATRIX_NN_TFLM_OP_CONV_2D,
                        MATRIX_NN_TFLM_EVAL_PHASE_SMOPA, matrix_op_index,
                        tile_m, tile_n, k_block);
        EmitSmopa();
        matrix_nn_tflm_retired_smopa += 1;
      }
      SetEvalProgress(MATRIX_NN_TFLM_OP_CONV_2D,
                      MATRIX_NN_TFLM_EVAL_PHASE_DUMP_REQUEST, matrix_op_index,
                      tile_m, tile_n, k_blocks - 1);
      MatrixNnTflmHostRequest dump = BaseRequest(
          MATRIX_NN_TFLM_REQ_DUMP_RAW_TILE, MATRIX_NN_TFLM_OP_CONV_2D,
          matrix_op_index, tile_m, tile_n, k_blocks - 1, k_blocks, m, n, k,
          std::min<uint32_t>(kTileM, m - tile_m * kTileM),
          std::min<uint32_t>(kTileN, n - tile_n * kTileN), 0, input_data,
          filter_data, bias_data, output_data, multiplier, shift);
      PublishRequest(dump);
      SetEvalProgress(MATRIX_NN_TFLM_OP_CONV_2D,
                      MATRIX_NN_TFLM_EVAL_PHASE_POSTPROCESS, matrix_op_index,
                      tile_m, tile_n, k_blocks - 1);
      PostprocessConvTile(input_data, input_shape, filter_data, filter_shape,
                          bias_data, output_shape, output_data, qparams,
                          multiplier, shift, tile_m, tile_n, m, n, k);
      matrix_nn_tflm_completed_output_tiles += 1;
      MaybeStopAfterTile();
    }
  }
  MaybeStopAfterMatrixOp();
  SetEvalProgress(MATRIX_NN_TFLM_OP_CONV_2D, MATRIX_NN_TFLM_EVAL_PHASE_DONE,
                  matrix_op_index, m_tiles, n_tiles, k_blocks);
  return kTfLiteOk;
}

TfLiteStatus MatrixDepthwiseEval(TfLiteContext* context, TfLiteNode* node) {
  SetEvalProgress(MATRIX_NN_TFLM_OP_DEPTHWISE_CONV_2D,
                  MATRIX_NN_TFLM_EVAL_PHASE_BEGIN,
                  matrix_nn_tflm_matrix_op_counter, 0, 0, 0);
  const auto& params =
      *(reinterpret_cast<TfLiteDepthwiseConvParams*>(node->builtin_data));

  const TfLiteEvalTensor* input =
      GetEvalInput(context, node, tflite::kDepthwiseConvInputTensor);
  const TfLiteEvalTensor* filter =
      GetEvalInput(context, node, tflite::kDepthwiseConvWeightsTensor);
  const TfLiteEvalTensor* bias =
      (NumInputs(node) == 3)
          ? GetEvalInput(context, node, tflite::kDepthwiseConvBiasTensor)
          : nullptr;
  TfLiteEvalTensor* output =
      GetEvalOutput(context, node, tflite::kDepthwiseConvOutputTensor);
  if (input->type != kTfLiteInt8 || filter->type != kTfLiteInt8 ||
      output->type != kTfLiteInt8) {
    matrix_nn_tflm_error = 2;
    SetEvalProgress(MATRIX_NN_TFLM_OP_DEPTHWISE_CONV_2D,
                    MATRIX_NN_TFLM_EVAL_PHASE_ERROR,
                    matrix_nn_tflm_matrix_op_counter, 0, 0, 0);
    return kTfLiteError;
  }

  const RuntimeShape input_shape = GetTensorShape(input);
  const RuntimeShape filter_shape = GetTensorShape(filter);
  const RuntimeShape output_shape = GetTensorShape(output);
  const uint32_t m = output_shape.Dims(1) * output_shape.Dims(2);
  const uint32_t n = output_shape.Dims(3);
  const uint32_t k = filter_shape.Dims(1) * filter_shape.Dims(2);
  if (n > kMaxOutputChannels) {
    matrix_nn_tflm_error = 5;
    SetEvalProgress(MATRIX_NN_TFLM_OP_DEPTHWISE_CONV_2D,
                    MATRIX_NN_TFLM_EVAL_PHASE_ERROR,
                    matrix_nn_tflm_matrix_op_counter, 0, 0, 0);
    return kTfLiteError;
  }

  SetEvalProgress(MATRIX_NN_TFLM_OP_DEPTHWISE_CONV_2D,
                  MATRIX_NN_TFLM_EVAL_PHASE_BUILD_PARAMS,
                  matrix_nn_tflm_matrix_op_counter, 0, 0, 0);
  tflite::MicroContext* micro_context = tflite::GetMicroContext(context);
  TfLiteTensor* input_tensor = micro_context->AllocateTempInputTensor(
      node, tflite::kDepthwiseConvInputTensor);
  TfLiteTensor* filter_tensor = micro_context->AllocateTempInputTensor(
      node, tflite::kDepthwiseConvWeightsTensor);
  TfLiteTensor* output_tensor = micro_context->AllocateTempOutputTensor(
      node, tflite::kDepthwiseConvOutputTensor);
  if (input_tensor == nullptr || filter_tensor == nullptr ||
      output_tensor == nullptr) {
    matrix_nn_tflm_error = 8;
    SetEvalProgress(MATRIX_NN_TFLM_OP_DEPTHWISE_CONV_2D,
                    MATRIX_NN_TFLM_EVAL_PHASE_ERROR,
                    matrix_nn_tflm_matrix_op_counter, 0, 0, 0);
    if (input_tensor != nullptr) {
      micro_context->DeallocateTempTfLiteTensor(input_tensor);
    }
    if (filter_tensor != nullptr) {
      micro_context->DeallocateTempTfLiteTensor(filter_tensor);
    }
    if (output_tensor != nullptr) {
      micro_context->DeallocateTempTfLiteTensor(output_tensor);
    }
    return kTfLiteError;
  }

  DepthwiseParams qparams = {};
  const bool params_ok = BuildDepthwiseParams(
      params, input_tensor, input_shape, filter_tensor, filter_shape,
      output_tensor, output_shape, n, &qparams, matrix_nn_tflm_output_multiplier,
      matrix_nn_tflm_output_shift);
  micro_context->DeallocateTempTfLiteTensor(input_tensor);
  micro_context->DeallocateTempTfLiteTensor(filter_tensor);
  micro_context->DeallocateTempTfLiteTensor(output_tensor);
  if (!params_ok) {
    matrix_nn_tflm_error = 6;
    SetEvalProgress(MATRIX_NN_TFLM_OP_DEPTHWISE_CONV_2D,
                    MATRIX_NN_TFLM_EVAL_PHASE_ERROR,
                    matrix_nn_tflm_matrix_op_counter, 0, 0, 0);
    return kTfLiteError;
  }

  const int8_t* input_data = GetTensorData<int8_t>(input);
  const int8_t* filter_data = GetTensorData<int8_t>(filter);
  const int32_t* bias_data = GetOptionalTensorData<int32_t>(bias);
  int8_t* output_data = GetTensorData<int8_t>(output);
  const int32_t* multiplier = matrix_nn_tflm_output_multiplier;
  const int32_t* shift = matrix_nn_tflm_output_shift;
  const uint32_t matrix_op_index = matrix_nn_tflm_matrix_op_counter++;

  const uint32_t m_tiles = CeilDiv(m, kTileM);
  const uint32_t k_blocks = CeilDiv(k, kBlockK);

  for (uint32_t tile_m = 0; tile_m < m_tiles; ++tile_m) {
    for (uint32_t channel = 0; channel < n; ++channel) {
      SetEvalProgress(MATRIX_NN_TFLM_OP_DEPTHWISE_CONV_2D,
                      MATRIX_NN_TFLM_EVAL_PHASE_ZERO_TILE, matrix_op_index,
                      tile_m, channel, 0);
      EmitZeroTiles();
      for (uint32_t k_block = 0; k_block < k_blocks; ++k_block) {
        SetEvalProgress(MATRIX_NN_TFLM_OP_DEPTHWISE_CONV_2D,
                        MATRIX_NN_TFLM_EVAL_PHASE_PRELOAD_REQUEST,
                        matrix_op_index, tile_m, channel, k_block);
        MatrixNnTflmHostRequest request = BaseRequest(
            MATRIX_NN_TFLM_REQ_PRELOAD_OPERANDS,
            MATRIX_NN_TFLM_OP_DEPTHWISE_CONV_2D, matrix_op_index, tile_m,
            channel, k_block, k_blocks, m, n, k,
            std::min<uint32_t>(kTileM, m - tile_m * kTileM), 1,
            std::min<uint32_t>(kBlockK, k - k_block * kBlockK), input_data,
            filter_data, bias_data, output_data, multiplier, shift);
        request.input_h = input_shape.Dims(1);
        request.input_w = input_shape.Dims(2);
        request.input_c = input_shape.Dims(3);
        request.output_h = output_shape.Dims(1);
        request.output_w = output_shape.Dims(2);
        request.output_c = output_shape.Dims(3);
        request.filter_h = filter_shape.Dims(1);
        request.filter_w = filter_shape.Dims(2);
        request.stride_h = qparams.stride_height;
        request.stride_w = qparams.stride_width;
        request.dilation_h = qparams.dilation_height_factor;
        request.dilation_w = qparams.dilation_width_factor;
        request.pad_h = qparams.padding_values.height;
        request.pad_w = qparams.padding_values.width;
        request.input_offset = qparams.input_offset;
        request.weights_offset = qparams.weights_offset;
        request.output_offset = qparams.output_offset;
        request.activation_min = qparams.quantized_activation_min;
        request.activation_max = qparams.quantized_activation_max;
        PublishRequest(request);
        SetEvalProgress(MATRIX_NN_TFLM_OP_DEPTHWISE_CONV_2D,
                        MATRIX_NN_TFLM_EVAL_PHASE_SMOPA, matrix_op_index,
                        tile_m, channel, k_block);
        EmitSmopa();
        matrix_nn_tflm_retired_smopa += 1;
      }
      SetEvalProgress(MATRIX_NN_TFLM_OP_DEPTHWISE_CONV_2D,
                      MATRIX_NN_TFLM_EVAL_PHASE_DUMP_REQUEST, matrix_op_index,
                      tile_m, channel, k_blocks - 1);
      MatrixNnTflmHostRequest dump = BaseRequest(
          MATRIX_NN_TFLM_REQ_DUMP_RAW_TILE, MATRIX_NN_TFLM_OP_DEPTHWISE_CONV_2D,
          matrix_op_index, tile_m, channel, k_blocks - 1, k_blocks, m, n, k,
          std::min<uint32_t>(kTileM, m - tile_m * kTileM), 1, 0, input_data,
          filter_data, bias_data, output_data, multiplier, shift);
      PublishRequest(dump);
      SetEvalProgress(MATRIX_NN_TFLM_OP_DEPTHWISE_CONV_2D,
                      MATRIX_NN_TFLM_EVAL_PHASE_POSTPROCESS, matrix_op_index,
                      tile_m, channel, k_blocks - 1);
      PostprocessDepthwiseTile(input_data, input_shape, filter_data,
                               filter_shape, bias_data, output_shape,
                               output_data, qparams, multiplier, shift, tile_m,
                               channel, m, k);
      matrix_nn_tflm_completed_output_tiles += 1;
      MaybeStopAfterTile();
    }
  }
  MaybeStopAfterMatrixOp();
  SetEvalProgress(MATRIX_NN_TFLM_OP_DEPTHWISE_CONV_2D,
                  MATRIX_NN_TFLM_EVAL_PHASE_DONE, matrix_op_index, m_tiles, n,
                  k_blocks);
  return kTfLiteOk;
}

TfLiteStatus MatrixConvPrepareTrace(TfLiteContext* context, TfLiteNode* node) {
  (void)context;
  (void)node;
  matrix_nn_tflm_main_heartbeat += 1;
  matrix_nn_tflm_prepare_counter += 1;
  matrix_nn_tflm_prepare_op_type = MATRIX_NN_TFLM_OP_CONV_2D;
  matrix_nn_tflm_prepare_phase = MATRIX_NN_TFLM_PREPARE_PHASE_BEGIN;
  matrix_nn_tflm_prepare_result = static_cast<uint32_t>(kTfLiteOk);
  matrix_nn_tflm_prepare_phase = MATRIX_NN_TFLM_PREPARE_PHASE_DONE;
  return kTfLiteOk;
}

TfLiteStatus MatrixDepthwisePrepareTrace(TfLiteContext* context,
                                         TfLiteNode* node) {
  (void)context;
  (void)node;
  matrix_nn_tflm_main_heartbeat += 1;
  matrix_nn_tflm_prepare_counter += 1;
  matrix_nn_tflm_prepare_op_type = MATRIX_NN_TFLM_OP_DEPTHWISE_CONV_2D;
  matrix_nn_tflm_prepare_phase = MATRIX_NN_TFLM_PREPARE_PHASE_BEGIN;
  matrix_nn_tflm_prepare_result = static_cast<uint32_t>(kTfLiteOk);
  matrix_nn_tflm_prepare_phase = MATRIX_NN_TFLM_PREPARE_PHASE_DONE;
  return kTfLiteOk;
}

TfLiteStatus TracePrepare(uint32_t op_type,
                          const TFLMRegistration& registration,
                          TfLiteContext* context, TfLiteNode* node) {
  matrix_nn_tflm_main_heartbeat += 1;
  matrix_nn_tflm_prepare_counter += 1;
  matrix_nn_tflm_prepare_op_type = op_type;
  matrix_nn_tflm_prepare_phase = MATRIX_NN_TFLM_PREPARE_PHASE_BEGIN;
  matrix_nn_tflm_prepare_result = 0xffffffffu;
  TfLiteStatus status = kTfLiteOk;
  if (registration.prepare != nullptr) {
    status = registration.prepare(context, node);
  }
  matrix_nn_tflm_prepare_result = static_cast<uint32_t>(status);
  matrix_nn_tflm_prepare_phase =
      status == kTfLiteOk ? MATRIX_NN_TFLM_PREPARE_PHASE_DONE
                          : MATRIX_NN_TFLM_PREPARE_PHASE_ERROR;
  return status;
}

TfLiteStatus ReshapePrepareTrace(TfLiteContext* context, TfLiteNode* node) {
  return TracePrepare(MATRIX_NN_TFLM_OP_RESHAPE, tflite::Register_RESHAPE(),
                      context, node);
}

TfLiteStatus AveragePoolPrepareTrace(TfLiteContext* context,
                                     TfLiteNode* node) {
  return TracePrepare(MATRIX_NN_TFLM_OP_AVERAGE_POOL_2D,
                      tflite::Register_AVERAGE_POOL_2D(), context, node);
}

TfLiteStatus SoftmaxPrepareTrace(TfLiteContext* context, TfLiteNode* node) {
  return TracePrepare(MATRIX_NN_TFLM_OP_SOFTMAX, tflite::Register_SOFTMAX(),
                      context, node);
}

TfLiteStatus StridedSlicePrepareTrace(TfLiteContext* context,
                                      TfLiteNode* node) {
  return TracePrepare(MATRIX_NN_TFLM_OP_STRIDED_SLICE,
                      tflite::Register_STRIDED_SLICE(), context, node);
}

TfLiteStatus PadPrepareTrace(TfLiteContext* context, TfLiteNode* node) {
  return TracePrepare(MATRIX_NN_TFLM_OP_PAD, tflite::Register_PAD(), context,
                      node);
}

TfLiteStatus MeanPrepareTrace(TfLiteContext* context, TfLiteNode* node) {
  return TracePrepare(MATRIX_NN_TFLM_OP_MEAN, tflite::Register_MEAN(), context,
                      node);
}

TfLiteStatus ShapePrepareTrace(TfLiteContext* context, TfLiteNode* node) {
  return TracePrepare(MATRIX_NN_TFLM_OP_SHAPE, tflite::Register_SHAPE(),
                      context, node);
}

TfLiteStatus PackPrepareTrace(TfLiteContext* context, TfLiteNode* node) {
  return TracePrepare(MATRIX_NN_TFLM_OP_PACK, tflite::Register_PACK(), context,
                      node);
}

}  // namespace

TFLMRegistration Register_MATRIX_CONV_2D() {
  TFLMRegistration registration = tflite::Register_CONV_2D();
  registration.prepare = MatrixConvPrepareTrace;
  registration.invoke = MatrixConvEval;
  return registration;
}

TFLMRegistration Register_MATRIX_DEPTHWISE_CONV_2D() {
  TFLMRegistration registration = tflite::Register_DEPTHWISE_CONV_2D();
  registration.prepare = MatrixDepthwisePrepareTrace;
  registration.invoke = MatrixDepthwiseEval;
  return registration;
}

TFLMRegistration Register_TRACE_RESHAPE() {
  TFLMRegistration registration = tflite::Register_RESHAPE();
  registration.prepare = ReshapePrepareTrace;
  return registration;
}

TFLMRegistration Register_TRACE_AVERAGE_POOL_2D() {
  TFLMRegistration registration = tflite::Register_AVERAGE_POOL_2D();
  registration.prepare = AveragePoolPrepareTrace;
  return registration;
}

TFLMRegistration Register_TRACE_SOFTMAX() {
  TFLMRegistration registration = tflite::Register_SOFTMAX();
  registration.prepare = SoftmaxPrepareTrace;
  return registration;
}

TFLMRegistration Register_TRACE_STRIDED_SLICE() {
  TFLMRegistration registration = tflite::Register_STRIDED_SLICE();
  registration.prepare = StridedSlicePrepareTrace;
  return registration;
}

TFLMRegistration Register_TRACE_PAD() {
  TFLMRegistration registration = tflite::Register_PAD();
  registration.prepare = PadPrepareTrace;
  return registration;
}

TFLMRegistration Register_TRACE_MEAN() {
  TFLMRegistration registration = tflite::Register_MEAN();
  registration.prepare = MeanPrepareTrace;
  return registration;
}

TFLMRegistration Register_TRACE_SHAPE() {
  TFLMRegistration registration = tflite::Register_SHAPE();
  registration.prepare = ShapePrepareTrace;
  return registration;
}

TFLMRegistration Register_TRACE_PACK() {
  TFLMRegistration registration = tflite::Register_PACK();
  registration.prepare = PackPrepareTrace;
  return registration;
}

}  // namespace coralnpu_v2::matrix_nn::mobilenet
