#ifndef TESTS_COCOTB_MATRIX_MATRIX_NN_MOBILENET_MATRIX_NN_TFLM_KERNELS_H_
#define TESTS_COCOTB_MATRIX_MATRIX_NN_MOBILENET_MATRIX_NN_TFLM_KERNELS_H_

#include "tensorflow/lite/micro/kernels/conv.h"
#include "tensorflow/lite/micro/kernels/depthwise_conv.h"
#include "tensorflow/lite/micro/kernels/micro_ops.h"

namespace coralnpu_v2::matrix_nn::mobilenet {

TFLMRegistration Register_MATRIX_CONV_2D();
TFLMRegistration Register_MATRIX_DEPTHWISE_CONV_2D();
TFLMRegistration Register_TRACE_RESHAPE();
TFLMRegistration Register_TRACE_AVERAGE_POOL_2D();
TFLMRegistration Register_TRACE_SOFTMAX();
TFLMRegistration Register_TRACE_STRIDED_SLICE();
TFLMRegistration Register_TRACE_PAD();
TFLMRegistration Register_TRACE_MEAN();
TFLMRegistration Register_TRACE_SHAPE();
TFLMRegistration Register_TRACE_PACK();

}  // namespace coralnpu_v2::matrix_nn::mobilenet

#endif  // TESTS_COCOTB_MATRIX_MATRIX_NN_MOBILENET_MATRIX_NN_TFLM_KERNELS_H_
