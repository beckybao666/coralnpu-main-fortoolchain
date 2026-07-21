"""Cocotb entrypoints for the TFLM-driven MobileNet MatrixCore flow."""

import cocotb

from matrix.matrix_nn.mobilenet.matrix_nn_tflm_testbench import (
    MatrixNNTflmRunConfig,
    run_matrix_nn_mobilenet_tflm,
)


@cocotb.test()
async def core_mini_matrix_nn_mobilenet_tflm_boot(dut):
    await run_matrix_nn_mobilenet_tflm(
        dut,
        MatrixNNTflmRunConfig(stop_before_allocate=True, timeout_cycles=100_000),
    )


@cocotb.test()
async def core_mini_matrix_nn_mobilenet_tflm_layer0_tile(dut):
    await run_matrix_nn_mobilenet_tflm(
        dut,
        MatrixNNTflmRunConfig(stop_after_output_tiles=1),
    )


@cocotb.test()
async def core_mini_matrix_nn_mobilenet_tflm_layer0_full(dut):
    await run_matrix_nn_mobilenet_tflm(
        dut,
        MatrixNNTflmRunConfig(stop_after_matrix_ops=1),
    )


@cocotb.test()
async def core_mini_matrix_nn_mobilenet_tflm_depthwise_layer1(dut):
    await run_matrix_nn_mobilenet_tflm(
        dut,
        MatrixNNTflmRunConfig(stop_after_matrix_ops=2),
    )


@cocotb.test()
async def core_mini_matrix_nn_mobilenet_tflm_full(dut):
    await run_matrix_nn_mobilenet_tflm(dut, MatrixNNTflmRunConfig())
