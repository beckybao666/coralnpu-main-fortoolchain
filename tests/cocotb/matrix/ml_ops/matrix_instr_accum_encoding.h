#ifndef TESTS_COCOTB_MATRIX_ML_OPS_MATRIX_INSTR_ACCUM_ENCODING_H_
#define TESTS_COCOTB_MATRIX_ML_OPS_MATRIX_INSTR_ACCUM_ENCODING_H_

#include <stddef.h>
#include <stdint.h>

#define MATRIX_ACCUM_REPEATS 10u
#define MATRIX_ACCUM_BASE_STEPS 36u

#define MATRIX_ACCUM_STEP_ID(base, repeat) \
  (1u + (((base) - 1u) * MATRIX_ACCUM_REPEATS) + (repeat))

#define MATRIX_ACCUM_ENCODE_WORD(funct7, zada, pm, pn, zn, zm) \
  ((((funct7) & 0x7fu) << 25) | (((zn) & 0x1fu) << 20) | \
   (((pm) & 0x7u) << 17) | (((pn) & 0x7u) << 14) | \
   (((zm) & 0x1fu) << 9) | (((zada) & 0x3u) << 7) | 0x2bu)

#define MATRIX_ACCUM_ZN(base, repeat) (((2u * (base)) + (3u * (repeat))) & 31u)
#define MATRIX_ACCUM_ZM(base, repeat) ((MATRIX_ACCUM_ZN((base), (repeat)) + 17u) & 31u)
#define MATRIX_ACCUM_PN(base, repeat) (((base) + (repeat)) & 7u)
#define MATRIX_ACCUM_PM(base, repeat) ((MATRIX_ACCUM_PN((base), (repeat)) + 3u + ((repeat) >> 3)) & 7u)

#define MATRIX_ACCUM_INNER_ZN_2V(base, repeat) ((((2u * (base)) + 2u * (repeat)) & 30u))
#define MATRIX_ACCUM_INNER_ZM_2V(base, repeat) ((MATRIX_ACCUM_INNER_ZN_2V((base), (repeat)) + 16u) & 30u)
#define MATRIX_ACCUM_INNER_ZN_4V(base, repeat) ((((4u * (base)) + 4u * (repeat)) & 28u))
#define MATRIX_ACCUM_INNER_ZM_4V(base, repeat) ((MATRIX_ACCUM_INNER_ZN_4V((base), (repeat)) + 16u) & 28u)

#define MATRIX_ACCUM_ENCODE_INNER_2V_OFF3(funct7, rv, off3, zn, zm) \
  ((((funct7) & 0x7fu) << 25) | ((((zm) >> 1) & 0xfu) << 21) | \
   ((((zn) >> 1) & 0xfu) << 15) | (((rv) & 0x3u) << 13) | \
   (((off3) & 0x7u) << 9) | 0x2bu)

#define MATRIX_ACCUM_ENCODE_INNER_4V_OFF3(funct7, rv, off3, zn, zm) \
  ((((funct7) & 0x7fu) << 25) | ((((zm) >> 2) & 0x7u) << 21) | \
   ((((zn) >> 2) & 0x7u) << 15) | (((rv) & 0x3u) << 13) | \
   (((off3) & 0x7u) << 9) | 0x2bu)

#define MATRIX_ACCUM_ENCODE_INNER_2V_OFF2(funct7, rv, off2, zn, zm) \
  ((((funct7) & 0x7fu) << 25) | ((((zm) >> 1) & 0xfu) << 21) | \
   ((((zn) >> 1) & 0xfu) << 15) | (((rv) & 0x3u) << 13) | \
   (((off2) & 0x3u) << 9) | 0x2bu)

#define MATRIX_ACCUM_ENCODE_INNER_4V_OFF2(funct7, rv, off2, zn, zm) \
  ((((funct7) & 0x7fu) << 25) | ((((zm) >> 2) & 0x7u) << 21) | \
   ((((zn) >> 2) & 0x7u) << 15) | (((rv) & 0x3u) << 13) | \
   (((off2) & 0x3u) << 9) | 0x2bu)

#define MATRIX_ACCUM_ENCODE_INNER_2V_O1(funct7, rv, o1, zn, zm) \
  ((((funct7) & 0x7fu) << 25) | ((((zm) >> 1) & 0xfu) << 21) | \
   ((((zn) >> 1) & 0xfu) << 15) | (((rv) & 0x3u) << 13) | \
   (((o1) & 0x1u) << 12) | 0x2bu)

#define MATRIX_ACCUM_ENCODE_INNER_4V_O1(funct7, rv, o1, zn, zm) \
  ((((funct7) & 0x7fu) << 25) | ((((zm) >> 2) & 0x7u) << 21) | \
   ((((zn) >> 2) & 0x7u) << 15) | (((rv) & 0x3u) << 13) | \
   (((o1) & 0x1u) << 12) | 0x2bu)

enum MatrixAccumEncodingKind : uint8_t {
  kMatrixAccumOuter = 0,
  kMatrixAccumInner2VOff3 = 1,
  kMatrixAccumInner4VOff3 = 2,
  kMatrixAccumInner2VOff2 = 3,
  kMatrixAccumInner4VOff2 = 4,
  kMatrixAccumInner2VO1 = 5,
  kMatrixAccumInner4VO1 = 6,
};

struct MatrixAccumStepDesc {
  uint32_t step_id;
  uint32_t base_step_id;
  uint32_t repeat_index;
  uint32_t word;
  uint8_t zada;
  uint8_t pm;
  uint8_t pn;
  uint8_t zn;
  uint8_t zm;
};

struct MatrixAccumBaseDesc {
  uint32_t base_step_id;
  uint8_t encoding_kind;
  uint8_t funct7;
  uint8_t zada;
  uint8_t rv;
  uint8_t offset;
};

static inline bool matrix_accum_valid_step_id(uint32_t step_id) {
  return step_id >= MATRIX_ACCUM_STEP_ID(1u, 0u) &&
         step_id <= MATRIX_ACCUM_STEP_ID(MATRIX_ACCUM_BASE_STEPS, MATRIX_ACCUM_REPEATS - 1u);
}

static inline MatrixAccumBaseDesc matrix_accum_base_desc(uint32_t base_step_id) {
  switch (base_step_id) {
    case 1:
      return {1, kMatrixAccumOuter, 0x0B, 0, 0, 0};
    case 2:
      return {2, kMatrixAccumOuter, 0x0C, 1, 0, 0};
    case 3:
      return {3, kMatrixAccumOuter, 0x0D, 2, 0, 0};
    case 4:
      return {4, kMatrixAccumOuter, 0x0E, 3, 0, 0};
    case 5:
      return {5, kMatrixAccumOuter, 0x0F, 0, 0, 0};
    case 6:
      return {6, kMatrixAccumOuter, 0x10, 1, 0, 0};
    case 7:
      return {7, kMatrixAccumOuter, 0x11, 2, 0, 0};
    case 8:
      return {8, kMatrixAccumOuter, 0x12, 3, 0, 0};
    case 9:
      return {9, kMatrixAccumOuter, 0x03, 0, 0, 0};
    case 10:
      return {10, kMatrixAccumOuter, 0x04, 1, 0, 0};
    case 11:
      return {11, kMatrixAccumOuter, 0x05, 1, 0, 0};
    case 12:
      return {12, kMatrixAccumOuter, 0x06, 2, 0, 0};
    case 13:
      return {13, kMatrixAccumOuter, 0x07, 3, 0, 0};
    case 14:
      return {14, kMatrixAccumOuter, 0x08, 0, 0, 0};
    case 15:
      return {15, kMatrixAccumOuter, 0x09, 1, 0, 0};
    case 16:
      return {16, kMatrixAccumOuter, 0x0A, 2, 0, 0};
    case 17:
      return {17, kMatrixAccumInner2VOff3, 0x1D, 0, 0, 1};
    case 18:
      return {18, kMatrixAccumInner4VOff3, 0x1E, 0, 1, 2};
    case 19:
      return {19, kMatrixAccumInner2VOff3, 0x1F, 0, 2, 3};
    case 20:
      return {20, kMatrixAccumInner2VOff3, 0x20, 0, 3, 4};
    case 21:
      return {21, kMatrixAccumInner4VOff3, 0x21, 0, 0, 5};
    case 22:
      return {22, kMatrixAccumInner4VOff3, 0x22, 0, 1, 6};
    case 23:
      return {23, kMatrixAccumInner2VOff2, 0x23, 0, 2, 1};
    case 24:
      return {24, kMatrixAccumInner4VOff2, 0x24, 0, 3, 2};
    case 25:
      return {25, kMatrixAccumInner2VOff3, 0x25, 0, 0, 7};
    case 26:
      return {26, kMatrixAccumInner4VOff3, 0x26, 0, 1, 0};
    case 27:
      return {27, kMatrixAccumInner2VOff3, 0x27, 0, 2, 2};
    case 28:
      return {28, kMatrixAccumInner4VOff3, 0x28, 0, 3, 3};
    case 29:
      return {29, kMatrixAccumInner2VOff2, 0x29, 0, 0, 3};
    case 30:
      return {30, kMatrixAccumInner4VOff2, 0x2A, 0, 1, 0};
    case 31:
      return {31, kMatrixAccumInner2VO1, 0x2B, 0, 2, 0};
    case 32:
      return {32, kMatrixAccumInner4VO1, 0x2C, 0, 3, 1};
    case 33:
      return {33, kMatrixAccumInner2VOff2, 0x2D, 0, 0, 1};
    case 34:
      return {34, kMatrixAccumInner4VOff2, 0x2E, 0, 1, 2};
    case 35:
      return {35, kMatrixAccumInner2VO1, 0x2F, 0, 2, 1};
    case 36:
      return {36, kMatrixAccumInner4VO1, 0x30, 0, 3, 0};
    default:
      return {0, 0, 0, 0, 0, 0};
  }
}

static inline uint32_t matrix_accum_encode_inner_word(
    const MatrixAccumBaseDesc& base,
    uint32_t zn,
    uint32_t zm) {
  switch (base.encoding_kind) {
    case kMatrixAccumInner2VOff3:
      return MATRIX_ACCUM_ENCODE_INNER_2V_OFF3(base.funct7, base.rv, base.offset, zn, zm);
    case kMatrixAccumInner4VOff3:
      return MATRIX_ACCUM_ENCODE_INNER_4V_OFF3(base.funct7, base.rv, base.offset, zn, zm);
    case kMatrixAccumInner2VOff2:
      return MATRIX_ACCUM_ENCODE_INNER_2V_OFF2(base.funct7, base.rv, base.offset, zn, zm);
    case kMatrixAccumInner4VOff2:
      return MATRIX_ACCUM_ENCODE_INNER_4V_OFF2(base.funct7, base.rv, base.offset, zn, zm);
    case kMatrixAccumInner2VO1:
      return MATRIX_ACCUM_ENCODE_INNER_2V_O1(base.funct7, base.rv, base.offset, zn, zm);
    case kMatrixAccumInner4VO1:
      return MATRIX_ACCUM_ENCODE_INNER_4V_O1(base.funct7, base.rv, base.offset, zn, zm);
    default:
      return 0;
  }
}

static inline MatrixAccumStepDesc matrix_accum_step_desc(uint32_t step_id) {
  if (!matrix_accum_valid_step_id(step_id)) {
    return {0, 0, 0, 0, 0, 0, 0, 0, 0};
  }

  const uint32_t zero_based = step_id - 1u;
  const uint32_t base_step_id = (zero_based / MATRIX_ACCUM_REPEATS) + 1u;
  const uint32_t repeat_index = zero_based % MATRIX_ACCUM_REPEATS;
  const MatrixAccumBaseDesc base = matrix_accum_base_desc(base_step_id);
  if (base.base_step_id == 0u) {
    return {0, 0, 0, 0, 0, 0, 0, 0, 0};
  }

  if (base.encoding_kind != kMatrixAccumOuter) {
    uint32_t zn = 0;
    uint32_t zm = 0;
    if (base.encoding_kind == kMatrixAccumInner2VOff3 ||
        base.encoding_kind == kMatrixAccumInner2VOff2 ||
        base.encoding_kind == kMatrixAccumInner2VO1) {
      zn = MATRIX_ACCUM_INNER_ZN_2V(base_step_id, repeat_index);
      zm = MATRIX_ACCUM_INNER_ZM_2V(base_step_id, repeat_index);
    } else {
      zn = MATRIX_ACCUM_INNER_ZN_4V(base_step_id, repeat_index);
      zm = MATRIX_ACCUM_INNER_ZM_4V(base_step_id, repeat_index);
    }
    return {
        step_id,
        base_step_id,
        repeat_index,
        matrix_accum_encode_inner_word(base, zn, zm),
        0,
        0,
        0,
        0,
        0,
    };
  }

  const uint32_t zn = MATRIX_ACCUM_ZN(base_step_id, repeat_index);
  const uint32_t zm = MATRIX_ACCUM_ZM(base_step_id, repeat_index);
  const uint32_t pn = MATRIX_ACCUM_PN(base_step_id, repeat_index);
  const uint32_t pm = MATRIX_ACCUM_PM(base_step_id, repeat_index);
  return {
      step_id,
      base_step_id,
      repeat_index,
      MATRIX_ACCUM_ENCODE_WORD(base.funct7, base.zada, pm, pn, zn, zm),
      base.zada,
      static_cast<uint8_t>(pm),
      static_cast<uint8_t>(pn),
      static_cast<uint8_t>(zn),
      static_cast<uint8_t>(zm),
  };
}

struct MatrixMsrfAddressPlan {
  uintptr_t lhs_addr;
  uintptr_t rhs_addr;
  uintptr_t out_addr;
  uint32_t msrf_offset_zero;
  uint32_t msrf_slice_base_zero;
};

static inline MatrixMsrfAddressPlan matrix_make_msrf_address_plan(
    volatile const int8_t* lhs,
    volatile const int8_t* rhs,
    volatile int32_t* out) {
  MatrixMsrfAddressPlan plan = {
      reinterpret_cast<uintptr_t>(lhs),
      reinterpret_cast<uintptr_t>(rhs),
      reinterpret_cast<uintptr_t>(out),
      0,
      0,
  };
  return plan;
}

#endif  // TESTS_COCOTB_MATRIX_ML_OPS_MATRIX_INSTR_ACCUM_ENCODING_H_
