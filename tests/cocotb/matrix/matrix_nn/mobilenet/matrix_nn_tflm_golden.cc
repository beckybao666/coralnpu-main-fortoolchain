#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iostream>
#include <string>
#include <vector>

#include "tensorflow/lite/core/c/common.h"
#include "tensorflow/lite/kernels/internal/common.h"
#include "tensorflow/lite/kernels/kernel_util.h"
#include "tensorflow/lite/micro/kernels/conv.h"
#include "tensorflow/lite/micro/kernels/depthwise_conv.h"
#include "tensorflow/lite/micro/kernels/micro_ops.h"
#include "tensorflow/lite/micro/micro_interpreter.h"
#include "tensorflow/lite/micro/micro_mutable_op_resolver.h"
#include "tensorflow/lite/micro/system_setup.h"
#include "tests/cocotb/tutorial/tfmicro/mobilenet_v1_025_224_int8_dummy.h"

namespace {

using MobilenetOpResolver = tflite::MicroMutableOpResolver<10>;
using tflite::ConvParams;
using tflite::DepthwiseParams;
using tflite::NumInputs;
using tflite::RuntimeShape;
using tflite::micro::GetEvalInput;
using tflite::micro::GetEvalOutput;
using tflite::micro::GetOptionalTensorData;
using tflite::micro::GetTensorData;
using tflite::micro::GetTensorShape;

constexpr uint32_t kTraceMagic = 0x4D4E474D;  // "MGNM" little-endian.
constexpr uint32_t kTraceVersion = 1;
constexpr uint32_t kOpConv2d = 1;
constexpr uint32_t kOpDepthwiseConv2d = 2;
constexpr int kDefaultTileM = 16;
constexpr int kDefaultTileN = 16;
constexpr int kDefaultKLanes = 4;
constexpr int kMaxOutputChannels = 2048;
constexpr int kInt8Min = -128;
constexpr int kInt8Max = 127;
constexpr uint32_t kNoLimit = 0xFFFFFFFFu;

struct Config {
  std::string input_bin;
  std::string trace_bin;
  int tile_m = kDefaultTileM;
  int tile_n = kDefaultTileN;
  int k_lanes = kDefaultKLanes;
  uint32_t stop_after_matrix_ops = kNoLimit;
  uint32_t stop_after_output_tiles = kNoLimit;
};

struct TileRecord {
  uint32_t matrix_op_index;
  uint32_t layer_id;
  uint32_t op_type;
  uint32_t tile_m;
  uint32_t tile_n;
  uint32_t m_valid;
  uint32_t n_valid;
  uint32_t k;
  int32_t raw[256];
};

struct LayerRecord {
  uint32_t matrix_op_index;
  uint32_t layer_id;
  uint32_t op_type;
  uint32_t rank;
  uint32_t shape[4];
  std::vector<int8_t> output;
};

struct TraceState {
  Config config;
  uint32_t matrix_op_counter = 0;
  uint32_t completed_output_tiles = 0;
  bool limit_reached = false;
  std::vector<TileRecord> tiles;
  std::vector<LayerRecord> layers;
  int8_t final_output[5] = {};
  int32_t multiplier[kMaxOutputChannels] = {};
  int32_t shift[kMaxOutputChannels] = {};
};

TraceState* g_trace = nullptr;

static uint32_t CeilDiv(uint32_t x, uint32_t y) {
  return (x + y - 1) / y;
}

static int32_t ClampInt32(int32_t value, int32_t lo, int32_t hi) {
  return std::min(std::max(value, lo), hi);
}

static bool GetAffineScaleAndZeroPoint(const TfLiteTensor* tensor, int channel,
                                       double* scale,
                                       int32_t* zero_point) {
  if (tensor->quantization.type != kTfLiteAffineQuantization ||
      tensor->quantization.params == nullptr) {
    return false;
  }
  const auto* quantization =
      static_cast<const TfLiteAffineQuantization*>(tensor->quantization.params);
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
    const int zp_index =
        quantization->zero_point->size == 1 ? 0 : static_cast<int>(channel);
    if (zp_index < 0 || zp_index >= quantization->zero_point->size) {
      return false;
    }
    *zero_point = quantization->zero_point->data[zp_index];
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
      *activation_min = std::max<int32_t>(kInt8Min, output_zero_point);
      return true;
    case kTfLiteActRelu6:
      *activation_min = std::max<int32_t>(kInt8Min, output_zero_point);
      *activation_max = QuantizeInt8Value(6.0, output_scale, output_zero_point);
      return true;
    case kTfLiteActReluN1To1:
      *activation_min = QuantizeInt8Value(-1.0, output_scale, output_zero_point);
      *activation_max = QuantizeInt8Value(1.0, output_scale, output_zero_point);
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
  const int total_padding =
      std::max(0, (output_size - 1) * stride + effective_filter_size -
                      input_size);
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
    QuantizeMultiplierForRequant(input_scale * filter_scale / output_scale,
                                 &multiplier[channel], &shift[channel]);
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
    QuantizeMultiplierForRequant(input_scale * filter_scale / output_scale,
                                 &multiplier[channel], &shift[channel]);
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

static int NhwcIndex(const RuntimeShape& shape, int b, int y, int x, int c) {
  return ((b * shape.Dims(1) + y) * shape.Dims(2) + x) * shape.Dims(3) + c;
}

static int ConvFilterIndex(const RuntimeShape& shape, int oc, int ky, int kx,
                           int ic) {
  return ((oc * shape.Dims(1) + ky) * shape.Dims(2) + kx) * shape.Dims(3) + ic;
}

static int DepthwiseFilterIndex(const RuntimeShape& shape, int ky, int kx,
                                int oc) {
  return ((0 * shape.Dims(1) + ky) * shape.Dims(2) + kx) * shape.Dims(3) + oc;
}

static uint32_t MatrixLayerId(uint32_t matrix_op_index) {
  static constexpr uint32_t kMatrixLayerIds[] = {
      0,  1,  2,  4,  5,  6,  7,  9,  10, 11, 12, 14, 15, 16,
      17, 18, 19, 20, 21, 22, 23, 24, 25, 27, 28, 29, 30, 32,
  };
  if (matrix_op_index >= sizeof(kMatrixLayerIds) / sizeof(kMatrixLayerIds[0])) {
    return matrix_op_index;
  }
  return kMatrixLayerIds[matrix_op_index];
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

static void RecordLayer(uint32_t matrix_op_index, uint32_t layer_id,
                        uint32_t op_type, const RuntimeShape& output_shape,
                        const int8_t* output_data) {
  LayerRecord record = {};
  record.matrix_op_index = matrix_op_index;
  record.layer_id = layer_id;
  record.op_type = op_type;
  record.rank = static_cast<uint32_t>(output_shape.DimensionsCount());
  uint32_t count = 1;
  for (int i = 0; i < output_shape.DimensionsCount() && i < 4; ++i) {
    record.shape[i] = static_cast<uint32_t>(output_shape.Dims(i));
    count *= record.shape[i];
  }
  record.output.assign(output_data, output_data + count);
  g_trace->layers.push_back(record);
}

static bool StopAfterTileLimit() {
  if (g_trace->config.stop_after_output_tiles == kNoLimit) {
    return false;
  }
  g_trace->limit_reached =
      g_trace->completed_output_tiles >=
      g_trace->config.stop_after_output_tiles;
  return g_trace->limit_reached;
}

static bool StopAfterMatrixOpLimit() {
  if (g_trace->config.stop_after_matrix_ops == kNoLimit) {
    return false;
  }
  g_trace->limit_reached =
      g_trace->matrix_op_counter >= g_trace->config.stop_after_matrix_ops;
  return g_trace->limit_reached;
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
                                uint32_t k, const int32_t* raw) {
  const int tile_m_size = g_trace->config.tile_m;
  const int tile_n_size = g_trace->config.tile_n;
  for (int row = 0; row < tile_m_size; ++row) {
    const uint32_t m_index = tile_m * tile_m_size + row;
    if (m_index >= m) {
      continue;
    }
    const int input_sum =
        ConvInputSum(input_data, input_shape, params, m_index, filter_shape,
                     output_shape, k);
    const int oh = m_index / output_shape.Dims(2);
    const int ow = m_index % output_shape.Dims(2);
    for (int col = 0; col < tile_n_size; ++col) {
      const uint32_t out_channel = tile_n * tile_n_size + col;
      if (out_channel >= n) {
        continue;
      }
      int32_t acc = raw[row * 16 + col];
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
                                     uint32_t k, const int32_t* raw) {
  const int tile_m_size = g_trace->config.tile_m;
  for (int row = 0; row < tile_m_size; ++row) {
    const uint32_t m_index = tile_m * tile_m_size + row;
    if (m_index >= m) {
      continue;
    }
    const int input_sum = DepthwiseInputSum(
        input_data, input_shape, params, m_index, filter_shape, output_shape,
        out_channel, k);
    int32_t acc = raw[row * 16];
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

static TfLiteStatus GoldenConvEval(TfLiteContext* context, TfLiteNode* node) {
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
    return kTfLiteError;
  }

  tflite::MicroContext* micro_context = tflite::GetMicroContext(context);
  TfLiteTensor* input_tensor =
      micro_context->AllocateTempInputTensor(node, tflite::kConvInputTensor);
  TfLiteTensor* filter_tensor =
      micro_context->AllocateTempInputTensor(node, tflite::kConvWeightsTensor);
  TfLiteTensor* output_tensor =
      micro_context->AllocateTempOutputTensor(node, tflite::kConvOutputTensor);
  if (input_tensor == nullptr || filter_tensor == nullptr ||
      output_tensor == nullptr) {
    return kTfLiteError;
  }

  ConvParams qparams = {};
  const bool params_ok =
      BuildConvParams(params, input_tensor, input_shape, filter_tensor,
                      filter_shape, output_tensor, output_shape, n, &qparams,
                      g_trace->multiplier, g_trace->shift);
  micro_context->DeallocateTempTfLiteTensor(input_tensor);
  micro_context->DeallocateTempTfLiteTensor(filter_tensor);
  micro_context->DeallocateTempTfLiteTensor(output_tensor);
  if (!params_ok) {
    return kTfLiteError;
  }

  const int8_t* input_data = GetTensorData<int8_t>(input);
  const int8_t* filter_data = GetTensorData<int8_t>(filter);
  const int32_t* bias_data = GetOptionalTensorData<int32_t>(bias);
  int8_t* output_data = GetTensorData<int8_t>(output);
  const uint32_t matrix_op_index = g_trace->matrix_op_counter++;
  const uint32_t layer_id = MatrixLayerId(matrix_op_index);
  const uint32_t m_tiles = CeilDiv(m, g_trace->config.tile_m);
  const uint32_t n_tiles = CeilDiv(n, g_trace->config.tile_n);
  const uint32_t k_blocks = CeilDiv(k, g_trace->config.k_lanes);

  for (uint32_t tile_m = 0; tile_m < m_tiles; ++tile_m) {
    for (uint32_t tile_n = 0; tile_n < n_tiles; ++tile_n) {
      TileRecord record = {};
      record.matrix_op_index = matrix_op_index;
      record.layer_id = layer_id;
      record.op_type = kOpConv2d;
      record.tile_m = tile_m;
      record.tile_n = tile_n;
      record.m_valid = std::min<uint32_t>(
          g_trace->config.tile_m, m - tile_m * g_trace->config.tile_m);
      record.n_valid = std::min<uint32_t>(
          g_trace->config.tile_n, n - tile_n * g_trace->config.tile_n);
      record.k = k;
      for (uint32_t k_block = 0; k_block < k_blocks; ++k_block) {
        for (int row = 0; row < g_trace->config.tile_m; ++row) {
          const uint32_t m_index = tile_m * g_trace->config.tile_m + row;
          for (int col = 0; col < g_trace->config.tile_n; ++col) {
            const uint32_t out_channel =
                tile_n * g_trace->config.tile_n + col;
            for (int lane = 0; lane < g_trace->config.k_lanes; ++lane) {
              const uint32_t kk = k_block * g_trace->config.k_lanes + lane;
              if (m_index >= m || out_channel >= n || kk >= k) {
                continue;
              }
              const int32_t a = ConvInputValue(input_data, input_shape, qparams,
                                               m_index, kk, filter_shape,
                                               output_shape);
              const int in_d = filter_shape.Dims(3);
              const int f_w = filter_shape.Dims(2);
              const int ic = kk % in_d;
              const int rem = kk / in_d;
              const int kx = rem % f_w;
              const int ky = rem / f_w;
              const int32_t b = filter_data[ConvFilterIndex(
                  filter_shape, out_channel, ky, kx, ic)];
              record.raw[row * 16 + col] += a * b;
            }
          }
        }
      }
      g_trace->tiles.push_back(record);
      PostprocessConvTile(input_data, input_shape, filter_data, filter_shape,
                          bias_data, output_shape, output_data, qparams,
                          g_trace->multiplier, g_trace->shift, tile_m, tile_n,
                          m, n, k, record.raw);
      g_trace->completed_output_tiles += 1;
      if (StopAfterTileLimit()) {
        RecordLayer(matrix_op_index, layer_id, kOpConv2d, output_shape,
                    output_data);
        return kTfLiteError;
      }
    }
  }
  RecordLayer(matrix_op_index, layer_id, kOpConv2d, output_shape, output_data);
  if (StopAfterMatrixOpLimit()) {
    return kTfLiteError;
  }
  return kTfLiteOk;
}

static TfLiteStatus GoldenDepthwiseEval(TfLiteContext* context,
                                        TfLiteNode* node) {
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
    return kTfLiteError;
  }

  const RuntimeShape input_shape = GetTensorShape(input);
  const RuntimeShape filter_shape = GetTensorShape(filter);
  const RuntimeShape output_shape = GetTensorShape(output);
  const uint32_t m = output_shape.Dims(1) * output_shape.Dims(2);
  const uint32_t n = output_shape.Dims(3);
  const uint32_t k = filter_shape.Dims(1) * filter_shape.Dims(2);
  if (n > kMaxOutputChannels) {
    return kTfLiteError;
  }

  tflite::MicroContext* micro_context = tflite::GetMicroContext(context);
  TfLiteTensor* input_tensor = micro_context->AllocateTempInputTensor(
      node, tflite::kDepthwiseConvInputTensor);
  TfLiteTensor* filter_tensor = micro_context->AllocateTempInputTensor(
      node, tflite::kDepthwiseConvWeightsTensor);
  TfLiteTensor* output_tensor = micro_context->AllocateTempOutputTensor(
      node, tflite::kDepthwiseConvOutputTensor);
  if (input_tensor == nullptr || filter_tensor == nullptr ||
      output_tensor == nullptr) {
    return kTfLiteError;
  }

  DepthwiseParams qparams = {};
  const bool params_ok =
      BuildDepthwiseParams(params, input_tensor, input_shape, filter_tensor,
                           filter_shape, output_tensor, output_shape, n,
                           &qparams, g_trace->multiplier, g_trace->shift);
  micro_context->DeallocateTempTfLiteTensor(input_tensor);
  micro_context->DeallocateTempTfLiteTensor(filter_tensor);
  micro_context->DeallocateTempTfLiteTensor(output_tensor);
  if (!params_ok) {
    return kTfLiteError;
  }

  const int8_t* input_data = GetTensorData<int8_t>(input);
  const int8_t* filter_data = GetTensorData<int8_t>(filter);
  const int32_t* bias_data = GetOptionalTensorData<int32_t>(bias);
  int8_t* output_data = GetTensorData<int8_t>(output);
  const uint32_t matrix_op_index = g_trace->matrix_op_counter++;
  const uint32_t layer_id = MatrixLayerId(matrix_op_index);
  const uint32_t m_tiles = CeilDiv(m, g_trace->config.tile_m);
  const uint32_t k_blocks = CeilDiv(k, g_trace->config.k_lanes);

  for (uint32_t tile_m = 0; tile_m < m_tiles; ++tile_m) {
    for (uint32_t channel = 0; channel < n; ++channel) {
      TileRecord record = {};
      record.matrix_op_index = matrix_op_index;
      record.layer_id = layer_id;
      record.op_type = kOpDepthwiseConv2d;
      record.tile_m = tile_m;
      record.tile_n = channel;
      record.m_valid = std::min<uint32_t>(
          g_trace->config.tile_m, m - tile_m * g_trace->config.tile_m);
      record.n_valid = 1;
      record.k = k;
      for (uint32_t k_block = 0; k_block < k_blocks; ++k_block) {
        for (int row = 0; row < g_trace->config.tile_m; ++row) {
          const uint32_t m_index = tile_m * g_trace->config.tile_m + row;
          for (int lane = 0; lane < g_trace->config.k_lanes; ++lane) {
            const uint32_t kk = k_block * g_trace->config.k_lanes + lane;
            if (m_index >= m || kk >= k) {
              continue;
            }
            const int32_t a = DepthwiseInputValue(
                input_data, input_shape, qparams, m_index, kk, filter_shape,
                output_shape, channel);
            const int f_w = filter_shape.Dims(2);
            const int kx = kk % f_w;
            const int ky = kk / f_w;
            const int32_t b =
                filter_data[DepthwiseFilterIndex(filter_shape, ky, kx, channel)];
            record.raw[row * 16] += a * b;
          }
        }
      }
      g_trace->tiles.push_back(record);
      PostprocessDepthwiseTile(input_data, input_shape, filter_data,
                               filter_shape, bias_data, output_shape,
                               output_data, qparams, g_trace->multiplier,
                               g_trace->shift, tile_m, channel, m, k,
                               record.raw);
      g_trace->completed_output_tiles += 1;
      if (StopAfterTileLimit()) {
        RecordLayer(matrix_op_index, layer_id, kOpDepthwiseConv2d,
                    output_shape, output_data);
        return kTfLiteError;
      }
    }
  }
  RecordLayer(matrix_op_index, layer_id, kOpDepthwiseConv2d, output_shape,
              output_data);
  if (StopAfterMatrixOpLimit()) {
    return kTfLiteError;
  }
  return kTfLiteOk;
}

static TFLMRegistration RegisterGoldenConv2D() {
  TFLMRegistration registration = tflite::Register_CONV_2D();
  registration.invoke = GoldenConvEval;
  return registration;
}

static TFLMRegistration RegisterGoldenDepthwiseConv2D() {
  TFLMRegistration registration = tflite::Register_DEPTHWISE_CONV_2D();
  registration.invoke = GoldenDepthwiseEval;
  return registration;
}

static bool RegisterOps(MobilenetOpResolver* op_resolver) {
  return op_resolver->AddConv2D(RegisterGoldenConv2D()) == kTfLiteOk &&
         op_resolver->AddDepthwiseConv2D(RegisterGoldenDepthwiseConv2D()) ==
             kTfLiteOk &&
         op_resolver->AddReshape() == kTfLiteOk &&
         op_resolver->AddAveragePool2D() == kTfLiteOk &&
         op_resolver->AddSoftmax() == kTfLiteOk &&
         op_resolver->AddStridedSlice() == kTfLiteOk &&
         op_resolver->AddPad() == kTfLiteOk &&
         op_resolver->AddMean() == kTfLiteOk &&
         op_resolver->AddShape() == kTfLiteOk &&
         op_resolver->AddPack() == kTfLiteOk;
}

template <typename T>
static void WriteScalar(std::ofstream* out, T value) {
  out->write(reinterpret_cast<const char*>(&value), sizeof(T));
}

static bool WriteTrace(const TraceState& trace) {
  std::ofstream out(trace.config.trace_bin, std::ios::binary);
  if (!out) {
    std::cerr << "failed to open trace output " << trace.config.trace_bin
              << "\n";
    return false;
  }
  WriteScalar(&out, kTraceMagic);
  WriteScalar(&out, kTraceVersion);
  WriteScalar(&out, static_cast<uint32_t>(trace.config.tile_m));
  WriteScalar(&out, static_cast<uint32_t>(trace.config.tile_n));
  WriteScalar(&out, static_cast<uint32_t>(trace.config.k_lanes));
  WriteScalar(&out, static_cast<uint32_t>(trace.tiles.size()));
  WriteScalar(&out, static_cast<uint32_t>(trace.layers.size()));
  WriteScalar(&out, static_cast<uint32_t>(5));
  for (const TileRecord& record : trace.tiles) {
    WriteScalar(&out, record.matrix_op_index);
    WriteScalar(&out, record.layer_id);
    WriteScalar(&out, record.op_type);
    WriteScalar(&out, record.tile_m);
    WriteScalar(&out, record.tile_n);
    WriteScalar(&out, record.m_valid);
    WriteScalar(&out, record.n_valid);
    WriteScalar(&out, record.k);
    out.write(reinterpret_cast<const char*>(record.raw), sizeof(record.raw));
  }
  for (const LayerRecord& record : trace.layers) {
    WriteScalar(&out, record.matrix_op_index);
    WriteScalar(&out, record.layer_id);
    WriteScalar(&out, record.op_type);
    WriteScalar(&out, record.rank);
    for (uint32_t dim : record.shape) {
      WriteScalar(&out, dim);
    }
    WriteScalar(&out, static_cast<uint32_t>(record.output.size()));
    out.write(reinterpret_cast<const char*>(record.output.data()),
              record.output.size());
  }
  out.write(reinterpret_cast<const char*>(trace.final_output), 5);
  return static_cast<bool>(out);
}

static bool ReadFile(const std::string& path, std::vector<uint8_t>* data) {
  std::ifstream in(path, std::ios::binary);
  if (!in) {
    std::cerr << "failed to open input " << path << "\n";
    return false;
  }
  in.seekg(0, std::ios::end);
  const std::streamoff size = in.tellg();
  in.seekg(0, std::ios::beg);
  data->resize(static_cast<size_t>(size));
  in.read(reinterpret_cast<char*>(data->data()), size);
  return static_cast<bool>(in);
}

static bool ParseUint32Arg(const std::string& text, uint32_t* out) {
  char* end = nullptr;
  const unsigned long value = std::strtoul(text.c_str(), &end, 0);
  if (end == text.c_str() || *end != '\0') {
    return false;
  }
  *out = static_cast<uint32_t>(value);
  return true;
}

static bool ParseIntArg(const std::string& text, int* out) {
  char* end = nullptr;
  const long value = std::strtol(text.c_str(), &end, 0);
  if (end == text.c_str() || *end != '\0') {
    return false;
  }
  *out = static_cast<int>(value);
  return true;
}

static bool ParseArgs(int argc, char** argv, Config* config) {
  for (int i = 1; i < argc; ++i) {
    const std::string arg(argv[i]);
    const auto eq = arg.find('=');
    const std::string key = eq == std::string::npos ? arg : arg.substr(0, eq);
    const std::string value = eq == std::string::npos ? "" : arg.substr(eq + 1);
    if (key == "--input_bin") {
      config->input_bin = value;
    } else if (key == "--trace_bin") {
      config->trace_bin = value;
    } else if (key == "--tile_m") {
      if (!ParseIntArg(value, &config->tile_m)) return false;
    } else if (key == "--tile_n") {
      if (!ParseIntArg(value, &config->tile_n)) return false;
    } else if (key == "--k_lanes") {
      if (!ParseIntArg(value, &config->k_lanes)) return false;
    } else if (key == "--stop_after_matrix_ops") {
      if (!ParseUint32Arg(value, &config->stop_after_matrix_ops)) return false;
    } else if (key == "--stop_after_output_tiles") {
      if (!ParseUint32Arg(value, &config->stop_after_output_tiles)) return false;
    } else {
      std::cerr << "unknown argument " << arg << "\n";
      return false;
    }
  }
  if (config->input_bin.empty() || config->trace_bin.empty()) {
    std::cerr << "--input_bin and --trace_bin are required\n";
    return false;
  }
  if (config->tile_m <= 0 || config->tile_m > 16 || config->tile_n <= 0 ||
      config->tile_n > 16 || config->k_lanes <= 0) {
    std::cerr << "invalid tile_m/tile_n/k_lanes\n";
    return false;
  }
  return true;
}

}  // namespace

int main(int argc, char** argv) {
  TraceState trace;
  if (!ParseArgs(argc, argv, &trace.config)) {
    return 2;
  }
  g_trace = &trace;

  std::vector<uint8_t> input_data;
  if (!ReadFile(trace.config.input_bin, &input_data)) {
    return 3;
  }
  if (input_data.size() != 224 * 224 * 3) {
    std::cerr << "input size " << input_data.size()
              << " != 224*224*3\n";
    return 4;
  }

  const tflite::Model* model =
      tflite::GetModel(g_25_224_int8_dummy_model_data);
  MobilenetOpResolver op_resolver;
  if (!RegisterOps(&op_resolver)) {
    std::cerr << "failed to register ops\n";
    return 5;
  }

  std::vector<uint8_t> tensor_arena(4 * 1024 * 1024);
  tflite::MicroInterpreter interpreter(model, op_resolver, tensor_arena.data(),
                                       tensor_arena.size());
  if (interpreter.AllocateTensors() != kTfLiteOk) {
    std::cerr << "AllocateTensors failed\n";
    return 6;
  }
  TfLiteTensor* input = interpreter.input(0);
  if (input == nullptr || input->bytes != input_data.size()) {
    std::cerr << "input tensor mismatch\n";
    return 7;
  }
  std::memcpy(input->data.data, input_data.data(), input_data.size());

  const TfLiteStatus invoke_status = interpreter.Invoke();
  const bool limit_stop =
      trace.config.stop_after_matrix_ops != kNoLimit ||
      trace.config.stop_after_output_tiles != kNoLimit;
  if (invoke_status != kTfLiteOk && (!limit_stop || !trace.limit_reached)) {
    std::cerr << "Invoke failed\n";
    return 8;
  }

  TfLiteTensor* output = interpreter.output(0);
  if (output != nullptr && output->bytes >= 5) {
    std::memcpy(trace.final_output, output->data.data, 5);
  }
  if (!WriteTrace(trace)) {
    return 9;
  }
  return 0;
}
