// CPC4MEGA65 (v1.7, auditoria A2-17): harness de la simulacion del sistema completo.
//
// Hace lo que en el MEGA65 hacen el framework M2M y el firmware QNICE:
//   - relojes: core 64 MHz, QNICE 50 MHz, HyperRAM 100 MHz;
//   - carga automatica de OS, BASIC y AMSDOS por el bus de QNICE (cpc_roms.vhd, CSR en IDLE);
//   - carga de un cartucho .CPR (--cart), del cartucho de sistema (--syscart) o de una ROM de
//     Dandanator (--dan) por el CSR de cpc_cart.vhd, como CRTROM del firmware, con el CPC ya
//     arrancado (igual que en el hardware: se carga desde el menu);
//   - la HyperRAM: modelo Avalon con rafagas y latencia;
//   - el teclado del MEGA65 (exploracion kb_key_num) y los joysticks;
//   - el video: un PPM por cuadro pedido.
//
// Uso:
//   Vfullsys [--roms boot.rom] [--model 0..3] [--plus] [--cart f.cpr] [--syscart f.cpr]
//         [--dan f.rom] [--load-at N] [--frames N] [--dump A-B] [--out DIR]
//         [--key NUM@A-B]... [--joy1 MASK@A-B]...
//   --roms: fichero con las paginas de 16 KB OS 6128, BASIC 1.1, AMSDOS (por defecto, el
//           boot.rom de MiSTer de Amstrad_MiSTer/releases).
//   --key:  numero de tecla del MEGA65 (keyboard.vhd) pulsada de los cuadros A a B.
//   --joy1: bits activos (16 up, 8 down, 4 left, 2 right, 1 fire) de los cuadros A a B.
// Escribe DIR/frame_NNNN.ppm y, al final, un resumen por la salida estandar.

#include "Vfullsys_top.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <string>
#include <vector>
#include <deque>

static Vfullsys_top* top;

// ---------------------------------------------------------------------------------------------
// Ficheros y opciones
// ---------------------------------------------------------------------------------------------
static std::vector<uint8_t> read_file(const std::string& p) {
   std::vector<uint8_t> d;
   FILE* f = fopen(p.c_str(), "rb");
   if (!f) { fprintf(stderr, "no puedo abrir %s\n", p.c_str()); exit(2); }
   uint8_t b[65536]; size_t n;
   while ((n = fread(b, 1, sizeof b, f)) > 0) d.insert(d.end(), b, b + n);
   fclose(f);
   return d;
}

struct Range { int val, a, b; };
static std::vector<Range> keys, joys;
static int frames_max = 60, dump_a = -1, dump_b = -1, load_at = 0, model = 0, plus = 0;
static std::string roms_path, cart_path, sys_path, dan_path, out_dir = ".";

// ---------------------------------------------------------------------------------------------
// Bus de QNICE: una cola de accesos. Cada uno se pone en un flanco de subida de QNICE y se da
// por hecho en el flanco de bajada en que q_wait esta a 0 (los dispositivos leen en bajada).
// ---------------------------------------------------------------------------------------------
enum Sel { S_ROM, S_SNA, S_CART, S_SYS, S_DAN };
struct QOp { Sel sel; int slot; uint32_t addr; uint16_t data; bool we; bool wait_ok; int idle; };
static std::deque<QOp> qops;
static bool q_active = false, q_done = false;
static uint16_t q_last_read = 0;

static void q_write(Sel s, int slot, uint32_t addr, uint16_t data) { qops.push_back({s, slot, addr, data, true, false, 0}); }
static void q_read(Sel s, uint32_t addr) { qops.push_back({s, 0, addr, 0, false, false, 0}); }
static void q_pause(int cycles) { qops.push_back({S_ROM, 0, 0, 0, false, false, cycles}); }

static const uint32_t CSR = 0xFFFF000;
enum { CSR_STATUS = 0x000, CSR_FS_LO = 0x001, CSR_FS_HI = 0x002, CSR_PARSEST = 0x010 };

static void q_set_sel(const QOp& o) {
   top->q_rom_sel  = o.sel == S_ROM;
   top->q_sna_sel  = o.sel == S_SNA;
   top->q_cart_sel = o.sel == S_CART;
   top->q_sys_sel  = o.sel == S_SYS;
   top->q_dan_sel  = o.sel == S_DAN;
   top->q_rom_slot = o.slot;
}

static void qnice_posedge() {
   if (q_active && q_done) {
      top->q_ce = 0; top->q_we = 0;
      q_active = false; q_done = false;
      qops.pop_front();
      return;                                  // un ciclo con CE a 0 entre accesos
   }
   if (!q_active && !qops.empty()) {
      QOp& o = qops.front();
      if (o.idle > 0) { if (--o.idle == 0) qops.pop_front(); return; }
      q_set_sel(o);
      top->q_addr = o.addr; top->q_wdata = o.data;
      top->q_ce = 1; top->q_we = o.we;
      q_active = true;
   }
}

static void qnice_negedge() {
   if (q_active && !q_done && !top->q_wait) {
      if (!qops.front().we) q_last_read = top->q_rdata;
      q_done = true;
   }
}

// Carga automatica del arranque: OS = hueco 16, BASIC = banco 0, AMSDOS = banco 7
static void queue_boot_roms(const std::vector<uint8_t>& r) {
   const int slot_of_page[3] = {16, 0, 7};
   for (int p = 0; p < 3; p++)
      for (int i = 0; i < 16384; i++) q_write(S_ROM, slot_of_page[p], i, r[p * 16384 + i]);
}

// Carga desde el menu (CRTROM del firmware): LDNG, tamano, bytes, OK
static void queue_crtrom(Sel s, const std::vector<uint8_t>& d) {
   q_write(s, 0, CSR | CSR_STATUS, 1);
   q_write(s, 0, CSR | CSR_FS_LO, d.size() & 0xFFFF);
   q_write(s, 0, CSR | CSR_FS_HI, d.size() >> 16);
   for (size_t i = 0; i < d.size(); i++) q_write(s, 0, i, d[i]);
   q_write(s, 0, CSR | CSR_STATUS, 3);
   q_pause(2000);
   q_read(s, CSR | CSR_PARSEST);
}

// ---------------------------------------------------------------------------------------------
// HyperRAM: 8 MB de palabras de 16 bits. Escrituras con rafaga, lecturas con latencia fija.
// ---------------------------------------------------------------------------------------------
static std::vector<uint16_t> hram(4 * 1024 * 1024, 0);
static int hw_left = 0; static uint32_t hw_addr = 0;
static int hr_left = 0, hr_delay = 0; static uint32_t hr_addr = 0;
static uint64_t hr_words_read = 0, hr_words_written = 0;

static void hr_posedge_before() {
   // Salidas del modelo para este flanco (se fijan antes de evaluar)
   top->hr_rdvalid = 0;
   if (hr_left > 0) {
      if (hr_delay > 0) hr_delay--;
      else {
         top->hr_readdata = hram[hr_addr & (hram.size() - 1)];
         top->hr_rdvalid = 1;
         hr_addr++; hr_left--; hr_words_read++;
      }
   }
   top->hr_waitreq = hr_left > 0;             // una lectura cada vez
}

static void hr_posedge_sample() {
   // Peticiones vistas en este flanco (valores antes del flanco)
   if (top->hr_waitreq) return;
   if (top->hr_write) {
      if (hw_left == 0) { hw_addr = top->hr_address; hw_left = top->hr_burstcount ? top->hr_burstcount : 1; }
      uint16_t& w = hram[hw_addr & (hram.size() - 1)];
      if (top->hr_byteenable & 1) w = (w & 0xFF00) | (top->hr_writedata & 0x00FF);
      if (top->hr_byteenable & 2) w = (w & 0x00FF) | (top->hr_writedata & 0xFF00);
      hw_addr++; hw_left--; hr_words_written++;
   } else if (top->hr_read && hr_left == 0) {
      hr_addr = top->hr_address; hr_left = top->hr_burstcount ? top->hr_burstcount : 1; hr_delay = 6;
   }
}

// ---------------------------------------------------------------------------------------------
// Video
// ---------------------------------------------------------------------------------------------
static int frame = 0;
static std::vector<uint8_t> fb; static int fb_w = 0, fb_h = 0, cur_x = 0;
static std::vector<uint8_t> line;
static int prev_hs = 0, prev_vs = 0;
static uint64_t frame_sum = 0;

static void save_frame() {
   if (frame < dump_a || frame > dump_b || fb_h == 0) return;
   char name[512]; snprintf(name, sizeof name, "%s/frame_%04d.ppm", out_dir.c_str(), frame);
   FILE* f = fopen(name, "wb");
   if (!f) return;
   fprintf(f, "P6\n%d %d\n255\n", fb_w, fb_h);
   for (int y = 0; y < fb_h; y++) {
      std::vector<uint8_t> row(fb_w * 3, 0);
      size_t n = std::min<size_t>(row.size(), fb.size() - (size_t)y * fb_w * 3);
      memcpy(row.data(), &fb[(size_t)y * fb_w * 3], n);
      fwrite(row.data(), 1, row.size(), f);
   }
   fclose(f);
}

static void video_sample() {
   if (top->video_ce) {
      if (!top->video_hblank && !top->video_vblank) {
         line.push_back(top->video_r); line.push_back(top->video_g); line.push_back(top->video_b);
         frame_sum += top->video_r + top->video_g + top->video_b;
      }
   }
   if (top->video_hs && !prev_hs) {
      if (!line.empty()) {
         int w = line.size() / 3;
         if (w > fb_w) { // ensancha
            std::vector<uint8_t> nfb((size_t)w * 3 * fb_h, 0);
            for (int y = 0; y < fb_h; y++) memcpy(&nfb[(size_t)y * w * 3], &fb[(size_t)y * fb_w * 3], (size_t)fb_w * 3);
            fb.swap(nfb); fb_w = w;
         }
         fb.resize((size_t)(fb_h + 1) * fb_w * 3, 0);
         memcpy(&fb[(size_t)fb_h * fb_w * 3], line.data(), line.size());
         fb_h++;
      }
      line.clear();
   }
   if (top->video_vs && !prev_vs) {
      save_frame();
      printf("cuadro %d: %dx%d suma %llu\n", frame, fb_w, fb_h, (unsigned long long)frame_sum);
      fflush(stdout);
      fb.clear(); fb_h = 0; frame_sum = 0; frame++;
   }
   prev_hs = top->video_hs; prev_vs = top->video_vs;
}

// ---------------------------------------------------------------------------------------------
// Teclado y joysticks
// ---------------------------------------------------------------------------------------------
static int kb_num = 0;
static void inputs_main_posedge() {
   kb_num = (kb_num + 1) % 80;
   top->kb_key_num = kb_num;
   bool pressed = false;
   for (auto& k : keys) if (k.val == kb_num && frame >= k.a && frame <= k.b) pressed = true;
   top->kb_pressed_n = !pressed;
   int j = 0;
   for (auto& r : joys) if (frame >= r.a && frame <= r.b) j |= r.val;
   top->joy1_n = (~j) & 0x1F;
   top->joy2_n = 0x1F;
}

static Range parse_range(const char* s) {
   Range r{0, 0, 0};
   if (sscanf(s, "%i@%d-%d", &r.val, &r.a, &r.b) != 3) { fprintf(stderr, "mal: %s\n", s); exit(2); }
   return r;
}

int main(int argc, char** argv) {
   Verilated::commandArgs(argc, argv);
   for (int i = 1; i < argc; i++) {
      std::string a = argv[i];
      auto next = [&]() { if (i + 1 >= argc) { fprintf(stderr, "falta valor: %s\n", a.c_str()); exit(2); } return std::string(argv[++i]); };
      if (a == "--roms") roms_path = next();
      else if (a == "--model") model = atoi(next().c_str());
      else if (a == "--plus") plus = 1;
      else if (a == "--cart") cart_path = next();
      else if (a == "--syscart") sys_path = next();
      else if (a == "--dan") dan_path = next();
      else if (a == "--load-at") load_at = atoi(next().c_str());
      else if (a == "--frames") frames_max = atoi(next().c_str());
      else if (a == "--dump") { std::string v = next(); sscanf(v.c_str(), "%d-%d", &dump_a, &dump_b); }
      else if (a == "--out") out_dir = next();
      else if (a == "--key") keys.push_back(parse_range(next().c_str()));
      else if (a == "--joy1") joys.push_back(parse_range(next().c_str()));
      else if (a[0] == '+') { /* opciones de Verilator */ }
      else { fprintf(stderr, "opcion desconocida: %s\n", a.c_str()); return 2; }
   }
   if (roms_path.empty()) { fprintf(stderr, "falta --roms (p. ej. Amstrad_MiSTer/releases/boot.rom)\n"); return 2; }
   std::vector<uint8_t> roms = read_file(roms_path);
   if (roms.size() < 3 * 16384) { fprintf(stderr, "%s: hacen falta 3 paginas\n", roms_path.c_str()); return 2; }

   top = new Vfullsys_top;
   top->model = model; top->model_plus = plus;
   top->reset_hard = 1; top->reset_soft = 0; top->qnice_rst = 1;
   top->kb_pressed_n = 1; top->joy1_n = 0x1F; top->joy2_n = 0x1F;

   if (!sys_path.empty()) queue_crtrom(S_SYS, read_file(sys_path));   // el Shell lo carga al arrancar
   queue_boot_roms(roms);
   bool media_queued = cart_path.empty() && dan_path.empty();

   // Tiempo en ps. Periodos: core 15625, QNICE 20000, HyperRAM 10000.
   const uint64_t P_MAIN = 15625, P_Q = 20000, P_HR = 10000;
   uint64_t t = 0, t_main = 0, t_q = 0, t_hr = 0;
   int clk_main = 0, clk_q = 0, clk_hr = 0;
   uint64_t main_cycles = 0;
   bool released = false;

   while (frame < frames_max && !Verilated::gotFinish()) {
      t = std::min({t_main, t_q, t_hr});
      bool e_main = t == t_main, e_q = t == t_q, e_hr = t == t_hr;
      if (e_main) { clk_main ^= 1; t_main += clk_main ? P_MAIN / 2 : P_MAIN - P_MAIN / 2; top->clk_main = clk_main; }
      if (e_q)    { clk_q ^= 1;    t_q += P_Q / 2;  top->clk_qnice = clk_q; }
      if (e_hr)   { clk_hr ^= 1;   t_hr += P_HR / 2; top->clk_hr = clk_hr; if (clk_hr) hr_posedge_sample(); }
      top->eval();
      // Despues del flanco: entradas nuevas para el siguiente
      if (e_hr && clk_hr) hr_posedge_before();
      if (e_q && clk_q) qnice_posedge();
      if (e_q && !clk_q) qnice_negedge();
      if (e_main && clk_main) { inputs_main_posedge(); video_sample(); main_cycles++; }
      top->eval();

      // Reset: QNICE sale enseguida; el CPC, cuando las ROMs estan cargadas
      if (main_cycles == 64) top->qnice_rst = 0;
      if (!released && qops.empty() && !q_active && main_cycles > 1000) {
         top->reset_hard = 0; released = true;
         printf("ROMs cargadas, CPC en marcha (%.2f ms)\n", t / 1e9);
      }
      if (released && !media_queued && frame >= load_at) {
         if (!cart_path.empty()) queue_crtrom(S_CART, read_file(cart_path));
         if (!dan_path.empty())  queue_crtrom(S_DAN, read_file(dan_path));
         media_queued = true;
         printf("cuadro %d: cargando %s\n", frame, cart_path.empty() ? dan_path.c_str() : cart_path.c_str());
      }
   }
   printf("fin: %d cuadros, %.1f ms, HyperRAM %llu palabras escritas / %llu leidas, plus=%d dan=%d, PARSEST=%u\n",
          frame, t / 1e9, (unsigned long long)hr_words_written, (unsigned long long)hr_words_read,
          top->cart_plus, top->cart_dan, q_last_read);
   top->final();
   delete top;
   return 0;
}
