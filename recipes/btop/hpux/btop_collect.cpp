/* Copyright 2021 Aristocratos (jakob@qvantnet.com)

   HP-UX 11.11 collector, from https://github.com/ccie10044/hpux-depots.
   Follows the layout of the NetBSD collector. The numbers come from pstat(2),
   the mount table, and the MIB-II interface table in libnm.

   Licensed under the Apache License, Version 2.0 (the "License");
   you may not use this file except in compliance with the License.
   You may obtain a copy of the License at

	   http://www.apache.org/licenses/LICENSE-2.0

   Unless required by applicable law or agreed to in writing, software
   distributed under the License is distributed on an "AS IS" BASIS,
   WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
   See the License for the specific language governing permissions and
   limitations under the License.

indent = tab
tab-size = 4
*/
#include <arpa/inet.h>
#include <fcntl.h>
#include <mntent.h>
#include <net/if.h>
#include <netinet/in.h>
#include <pthread.h>
#include <pwd.h>
#include <sys/ioctl.h>
#include <sys/param.h>
#include <sys/pstat.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/time.h>
#include <sys/types.h>
#include <unistd.h>

//? <sys/mib.h> has no C++ guards. It defines the argument of get_physical_stat()
//? and never declares the function, which is in libnm.
extern "C" {
#include <sys/mib.h>
int get_physical_stat(nmapi_phystat *, unsigned int *);
}

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <numeric>
#include <ranges>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

#include <fmt/format.h>

#include "../btop_config.hpp"
#include "../btop_log.hpp"
#include "../btop_shared.hpp"
#include "../btop_tools.hpp"

using std::clamp, std::string_literals::operator""s, std::cmp_equal, std::cmp_less, std::cmp_greater;
using std::numeric_limits, std::round, std::max, std::min;
namespace fs = std::filesystem;
namespace rng = std::ranges;
using namespace Tools;

//? HP-UX 11.11 has no getifaddrs(). Build the list btop needs from SIOCGIFCONF.
int getifaddrs(struct ifaddrs **ifap) {
	*ifap = nullptr;
	const int fd = socket(AF_INET, SOCK_DGRAM, 0);
	if (fd < 0) return -1;

	char buf[8192];
	struct ifconf ifc;
	ifc.ifc_len = sizeof(buf);
	ifc.ifc_buf = buf;
	if (ioctl(fd, SIOCGIFCONF, &ifc) < 0) {
		close(fd);
		return -1;
	}

	struct ifaddrs *head = nullptr;
	struct ifaddrs *tail = nullptr;
	const int count = ifc.ifc_len / sizeof(struct ifreq);
	for (int i = 0; i < count; i++) {
		const struct ifreq *ifr = &ifc.ifc_req[i];
		auto *ifa = static_cast<struct ifaddrs *>(calloc(1, sizeof(struct ifaddrs)));
		if (ifa == nullptr) break;
		ifa->ifa_name = strdup(ifr->ifr_name);
		ifa->ifa_addr = static_cast<struct sockaddr *>(malloc(sizeof(struct sockaddr)));
		if (ifa->ifa_addr != nullptr) memcpy(ifa->ifa_addr, &ifr->ifr_addr, sizeof(struct sockaddr));

		struct ifreq flags;
		memset(&flags, 0, sizeof(flags));
		strncpy(flags.ifr_name, ifr->ifr_name, sizeof(flags.ifr_name) - 1);
		if (ioctl(fd, SIOCGIFFLAGS, &flags) == 0) ifa->ifa_flags = flags.ifr_flags;

		if (head == nullptr) head = ifa;
		else tail->ifa_next = ifa;
		tail = ifa;
	}
	close(fd);
	*ifap = head;
	return 0;
}

void freeifaddrs(struct ifaddrs *ifa) {
	while (ifa != nullptr) {
		struct ifaddrs *next = ifa->ifa_next;
		free(ifa->ifa_name);
		free(ifa->ifa_addr);
		free(ifa);
		ifa = next;
	}
}

//? --------------------------------------------------- FUNCTIONS -----------------------------------------------------

namespace Cpu {
	vector<long long> core_old_totals;
	vector<long long> core_old_idles;
	vector<string> available_fields = {"total"};
	vector<string> available_sensors = {"Auto"};
	cpu_info current_cpu;
	bool got_sensors = false, cpu_temp_only = false, supports_watts = false;

	//* Get current cpu clock speed
	string get_cpuHz();

	//* Build a cpu name from the machine model string and HP's model table
	string get_cpuName();

	std::unordered_map<int, int> core_mapping;

	//? Indexes into the cpu time arrays that pstat returns, from <sys/dk.h>
	enum : int { ST_USER = 0, ST_NICE = 1, ST_SYS = 2, ST_IDLE = 3, ST_WAIT = 4, ST_BLOCK = 5, ST_SWAIT = 6, ST_INTR = 7, ST_SSYS = 8, ST_COUNT = 9 };
}  // namespace Cpu

namespace Mem {
	double old_uptime;
}

namespace Shared {

	uint64_t totalMem;
	long pageSize, clkTck, coreCount, physicalCoreCount, arg_max;
	long bootTime;

	void init() {
		//? The default stack of a new thread is 64 KiB on HP-UX, which the runner thread overruns.
		if (pthread_default_stacksize_np(8 << 20, nullptr) != 0) {
			Logger::warning("Could not raise the default thread stack size.");
		}

		//? Shared global variables init
		struct pst_static pst;
		if (pstat_getstatic(&pst, sizeof(pst), 1, 0) == -1) {
			throw std::runtime_error("pstat_getstatic() failed");
		}
		struct pst_dynamic psd;
		if (pstat_getdynamic(&psd, sizeof(psd), 1, 0) == -1) {
			throw std::runtime_error("pstat_getdynamic() failed");
		}

		coreCount = psd.psd_proc_cnt;
		if (coreCount < 1) {
			coreCount = 1;
			Logger::warning("Could not determine number of cores, defaulting to 1.");
		}
		physicalCoreCount = coreCount;

		pageSize = pst.page_size;
		if (pageSize <= 0) {
			pageSize = 4096;
			Logger::warning("Could not get system page size. Defaulting to 4096, processes memory usage might be incorrect.");
		}

		clkTck = sysconf(_SC_CLK_TCK);
		if (clkTck <= 0) {
			clkTck = 100;
			Logger::warning("Could not get system clock ticks per second. Defaulting to 100, processes cpu usage might be incorrect.");
		}

		totalMem = static_cast<uint64_t>(pst.physical_memory) * pageSize;
		bootTime = pst.boot_time;

		//* Get maximum length of process arguments
		arg_max = sysconf(_SC_ARG_MAX);

		//? Init for namespace Cpu
		Cpu::current_cpu.core_percent.insert(Cpu::current_cpu.core_percent.begin(), Shared::coreCount, {});
		Cpu::current_cpu.temp.insert(Cpu::current_cpu.temp.begin(), Shared::coreCount + 1, {});
		Cpu::core_old_totals.insert(Cpu::core_old_totals.begin(), Shared::coreCount, 0);
		Cpu::core_old_idles.insert(Cpu::core_old_idles.begin(), Shared::coreCount, 0);
		Cpu::collect();
		for (auto &[field, vec] : Cpu::current_cpu.cpu_percent) {
			if (not vec.empty() and not v_contains(Cpu::available_fields, field)) Cpu::available_fields.push_back(field);
		}
		Cpu::cpuName = Cpu::get_cpuName();
		Cpu::got_sensors = false;
		Cpu::core_mapping = Cpu::get_core_mapping();

		//? Init for namespace Mem
		Mem::old_uptime = system_uptime();
		Mem::collect();
	}
}  // namespace Shared

namespace Cpu {
	string cpuName;
	string cpuHz;
	bool has_battery = false;
	tuple<int, float, long, string> current_bat;

	const array<string, 6> time_names = {"user", "nice", "system", "idle", "iowait", "irq"};

	std::unordered_map<string, long long> cpu_old = {
		{"totals", 0},
		{"idles", 0},
		{"user", 0},
		{"nice", 0},
		{"system", 0},
		{"idle", 0},
		{"iowait", 0},
		{"irq", 0}
	};

	//? The box title has room for about 15 characters, so this is the chip and
	//? the short model, "PA8700 C3700". HP ships the table that maps a model to its chip.
	string get_cpuName() {
		char buf[128];
		string model;
		if (const size_t len = confstr(_CS_MACHINE_MODEL, buf, sizeof(buf)); len > 0 and len <= sizeof(buf)) model = buf;
		if (model.empty()) return "PA-RISC";
		//? "9000/785/C3700" -> "C3700"
		const string short_model = model.substr(model.rfind('/') + 1);
		for (const char *table : {"/usr/sam/lib/mo/sched.models", "/opt/langtools/lib/sched.models"}) {
			std::ifstream in(table);
			for (string line; std::getline(in, line);) {
				std::istringstream fields(line);
				string name, arch, chip;
				if (fields >> name >> arch >> chip and name == short_model) return chip + ' ' + short_model;
			}
		}
		return model;
	}

	string get_cpuHz() {
		struct pst_processor psp;
		if (pstat_getprocessor(&psp, sizeof(psp), 1, 0) != 1) return "";
		//? The interval timer counts once per cpu cycle
		const uint64_t mhz = static_cast<uint64_t>(psp.psp_iticksperclktick) * Shared::clkTck / 1'000'000;
		if (mhz == 0) return "";
		if (mhz >= 1000) return fmt::format("{}.{} GHz", mhz / 1000, mhz / 100 % 10);
		return fmt::format("{} MHz", mhz);
	}

	auto get_core_mapping() -> std::unordered_map<int, int> {
		std::unordered_map<int, int> mapping;
		for (long i = 0; i < Shared::coreCount; i++) mapping[i] = i;
		return mapping;
	}

	auto get_battery() -> tuple<int, float, long, string> {
		return {0, 0.0, 0, ""};
	}

	auto collect(bool no_update) -> cpu_info & {
		if (Runner::stopping or (no_update and not current_cpu.cpu_percent.at("total").empty()))
			return current_cpu;
		auto &cpu = current_cpu;

		struct pst_dynamic psd;
		if (pstat_getdynamic(&psd, sizeof(psd), 1, 0) == -1) {
			Logger::error("failed to get load averages");
		} else {
			cpu.load_avg[0] = psd.psd_avg_1_min;
			cpu.load_avg[1] = psd.psd_avg_5_min;
			cpu.load_avg[2] = psd.psd_avg_15_min;
		}

		vector<struct pst_processor> cpu_time(Shared::coreCount);
		if (pstat_getprocessor(cpu_time.data(), sizeof(struct pst_processor), Shared::coreCount, 0) < 1) {
			Logger::error("failed to get CPU time");
			return current_cpu;
		}

		long long global_totals = 0;
		long long global_idles = 0;
		vector<long long> times_summed(time_names.size(), 0);

		for (long i = 0; i < Shared::coreCount; i++) {
			const auto &t = cpu_time[i].psp_cpu_time;
			//? 0=user, 1=nice, 2=system, 3=idle, 4=iowait, 5=irq
			const array<long long, 6> times = {
				static_cast<long long>(t[ST_USER]),
				static_cast<long long>(t[ST_NICE]),
				static_cast<long long>(t[ST_SYS]) + t[ST_SSYS],
				static_cast<long long>(t[ST_IDLE]) + t[ST_BLOCK] + t[ST_SWAIT],
				static_cast<long long>(t[ST_WAIT]),
				static_cast<long long>(t[ST_INTR])
			};
			for (size_t x = 0; x < times.size(); x++) times_summed.at(x) += times.at(x);

			try {
				//? All values
				const long long totals = std::accumulate(times.begin(), times.end(), 0ll);

				//? Idle time, with time spent waiting on I/O counted as idle
				const long long idles = times.at(3) + times.at(4);

				global_totals += totals;
				global_idles += idles;

				//? Calculate cpu total for each core
				if (i > Shared::coreCount) break;
				const long long calc_totals = max(0ll, totals - core_old_totals.at(i));
				const long long calc_idles = max(0ll, idles - core_old_idles.at(i));
				core_old_totals.at(i) = totals;
				core_old_idles.at(i) = idles;

				cpu.core_percent.at(i).push_back(calc_totals > 0 ? clamp((long long)round((double)(calc_totals - calc_idles) * 100 / calc_totals), 0ll, 100ll) : 0ll);

				//? Reduce size if there are more values than needed for graph
				if (cpu.core_percent.at(i).size() > 40) cpu.core_percent.at(i).pop_front();

			} catch (const std::exception &e) {
				Logger::error("Cpu::collect() : {}", e.what());
				throw std::runtime_error(fmt::format("collect() : {}", e.what()));
			}
		}

		const long long calc_totals = max(1ll, global_totals - cpu_old.at("totals"));
		const long long calc_idles = max(1ll, global_idles - cpu_old.at("idles"));

		//? Populate cpu.cpu_percent with all fields from syscall
		for (int ii = 0; const auto &val : times_summed) {
			cpu.cpu_percent.at(time_names.at(ii)).push_back(clamp((long long)round((double)(val - cpu_old.at(time_names.at(ii))) * 100 / calc_totals), 0ll, 100ll));
			cpu_old.at(time_names.at(ii)) = val;

			//? Reduce size if there are more values than needed for graph
			while (cmp_greater(cpu.cpu_percent.at(time_names.at(ii)).size(), width * 2)) cpu.cpu_percent.at(time_names.at(ii)).pop_front();

			ii++;
		}

		cpu_old.at("totals") = global_totals;
		cpu_old.at("idles") = global_idles;

		//? Total usage of cpu
		cpu.cpu_percent.at("total").push_back(clamp((long long)round((double)(calc_totals - calc_idles) * 100 / calc_totals), 0ll, 100ll));

		//? Reduce size if there are more values than needed for graph
		while (cmp_greater(cpu.cpu_percent.at("total").size(), width * 2)) cpu.cpu_percent.at("total").pop_front();

		if (Config::getB("show_cpu_freq")) {
			auto hz = get_cpuHz();
			if (hz != "") {
				cpuHz = hz;
			}
		}

		return current_cpu;
	}
}  // namespace Cpu

namespace Mem {
	bool has_swap = false;
	int disk_ios = 0;
	vector<string> last_found;

	mem_info current_mem{};

	//? Logical volume of each mounted device, as major and minor number in one key
	std::unordered_map<string, int64_t> disk_lv;

	uint64_t get_totalMem() {
		return Shared::totalMem;
	}

	static int64_t lv_key(const int64_t dev_major, const int64_t dev_minor) {
		return (dev_major << 32) | (dev_minor & 0xffffffffll);
	}

	void assign_values(struct disk_info& disk, int64_t readBytes, int64_t writeBytes) {
		disk_ios++;
		if (disk.io_read.empty()) {
			disk.io_read.push_back(0);
		} else {
			disk.io_read.push_back(max((int64_t)0, (readBytes - disk.old_io.at(0))));
		}
		disk.old_io.at(0) = readBytes;
		while (cmp_greater(disk.io_read.size(), width * 2)) disk.io_read.pop_front();

		if (disk.io_write.empty()) {
			disk.io_write.push_back(0);
		} else {
			disk.io_write.push_back(max((int64_t)0, (writeBytes - disk.old_io.at(1))));
		}
		disk.old_io.at(1) = writeBytes;
		while (cmp_greater(disk.io_write.size(), width * 2)) disk.io_write.pop_front();

		// no io times - need to push something anyway or we'll get an ABORT
		if (disk.io_activity.empty())
			disk.io_activity.push_back(0);
		else
			disk.io_activity.push_back(clamp((long)round((double)(disk.io_write.back() + disk.io_read.back()) / (1 << 20)), 0l, 100l));
		while (cmp_greater(disk.io_activity.size(), width * 2)) disk.io_activity.pop_front();
	}

	//? Read and write totals per LVM logical volume. pstat counts them in 1024 byte blocks.
	void collect_disk(std::unordered_map<string, disk_info> &disks) {
		std::unordered_map<int64_t, array<int64_t, 2>> lv_io;
		struct pst_lvinfo lv[16];
		int idx = 0;
		int count;
		while ((count = pstat_getlv(lv, sizeof(lv[0]), 16, idx)) > 0) {
			for (int i = 0; i < count; i++) {
				lv_io[lv_key(lv[i].psl_dev.psd_major, lv[i].psl_dev.psd_minor)] = {
					static_cast<int64_t>(lv[i].psl_rcount) * 1024,
					static_cast<int64_t>(lv[i].psl_wcount) * 1024
				};
			}
			idx = lv[count - 1].psl_idx + 1;
		}

		for (auto &[mountpoint, disk] : disks) {
			if (not disk_lv.contains(mountpoint)) continue;
			if (const auto io = lv_io.find(disk_lv.at(mountpoint)); io != lv_io.end()) {
				assign_values(disk, io->second[0], io->second[1]);
			}
		}
	}

	auto collect(bool no_update) -> mem_info & {
		if (Runner::stopping or (no_update and not current_mem.percent.at("used").empty()))
			return current_mem;

		auto show_swap = Config::getB("show_swap");
		auto show_disks = Config::getB("show_disks");
		auto swap_disk = Config::getB("swap_disk");
		auto &mem = current_mem;

		//? pstat on 11.11 does not report the size of the buffer cache, so it is counted as used
		struct pst_dynamic psd;
		uint64_t memFree = 0;
		if (pstat_getdynamic(&psd, sizeof(psd), 1, 0) == -1) {
			Logger::error("pstat_getdynamic() failed");
		} else {
			memFree = static_cast<uint64_t>(psd.psd_free) * Shared::pageSize;
		}
		if (memFree > Shared::totalMem) memFree = Shared::totalMem;
		mem.stats.at("used") = Shared::totalMem - memFree;
		mem.stats.at("available") = memFree;
		mem.stats.at("cached") = 0;
		mem.stats.at("free") = memFree;

		if (show_swap) {
			uint64_t swap_total = 0, swap_free = 0;
			struct pst_swapinfo pss;
			int idx = 0;
			while (pstat_getswap(&pss, sizeof(pss), 1, idx) == 1) {
				idx = pss.pss_idx + 1;
				if (not (pss.pss_flags & SW_ENABLED)) continue;
				//? Device swap is sized in 1024 byte blocks, file system swap in swapchunks
				if (pss.pss_flags & SW_BLOCK)
					swap_total += static_cast<uint64_t>(pss.pss_nblks) * 1024;
				else
					swap_total += static_cast<uint64_t>(pss.pss_allocated) * pss.pss_swapchunk * 1024;
				swap_free += static_cast<uint64_t>(pss.pss_nfpgs) * Shared::pageSize;
			}
			if (swap_free > swap_total) swap_free = swap_total;
			mem.stats.at("swap_total") = swap_total;
			mem.stats.at("swap_used") = swap_total - swap_free;
			mem.stats.at("swap_free") = swap_free;
		}

		if (show_swap and mem.stats.at("swap_total") > 0) {
			for (const auto &name : swap_names) {
				mem.percent.at(name).push_back(round((double)mem.stats.at(name) * 100 / mem.stats.at("swap_total")));
				while (cmp_greater(mem.percent.at(name).size(), width * 2))
					mem.percent.at(name).pop_front();
			}
			has_swap = true;
		} else
			has_swap = false;
		//? Calculate percentages
		for (const auto &name : mem_names) {
			mem.percent.at(name).push_back(round((double)mem.stats.at(name) * 100 / Shared::totalMem));
			while (cmp_greater(mem.percent.at(name).size(), width * 2))
				mem.percent.at(name).pop_front();
		}

		if (show_disks) {
			double uptime = system_uptime();
			auto &disks_filter = Config::getS("disks_filter");
			bool filter_exclude = false;
			const auto only_physical = Config::getB("only_physical");
			auto &disks = mem.disks;
			vector<string> filter;
			if (not disks_filter.empty()) {
				filter = ssplit(disks_filter);
				if (filter.at(0).starts_with("exclude=")) {
					filter_exclude = true;
					filter.at(0) = filter.at(0).substr(8);
				}
			}

			vector<string> found;
			found.reserve(last_found.size());
			if (FILE *mnttab = setmntent(MNT_MNTTAB, "r"); mnttab != nullptr) {
				struct mntent *mnt;
				while ((mnt = getmntent(mnttab)) != nullptr) {
					const string fstype = mnt->mnt_type;
					const string dev = mnt->mnt_fsname;
					//? "ignore" is the automounter
					if (fstype == "ignore") continue;
					if (only_physical and not dev.starts_with("/dev/"))
						continue;

					const string mountpoint = mnt->mnt_dir;

					//? Match filter if not empty
					if (not filter.empty()) {
						bool match = v_contains(filter, mountpoint);
						if ((filter_exclude and match) or (not filter_exclude and not match))
							continue;
					}

					found.push_back(mountpoint);
					if (not disks.contains(mountpoint)) {
						disks[mountpoint] = disk_info{dev, fs::path(mountpoint).filename()};

						if (disks.at(mountpoint).name.empty())
							disks.at(mountpoint).name = (mountpoint == "/" ? "root" : mountpoint);

						disk_lv.erase(mountpoint);
						if (struct stat sb; stat(dev.c_str(), &sb) == 0 and S_ISBLK(sb.st_mode))
							disk_lv[mountpoint] = lv_key(major(sb.st_rdev), minor(sb.st_rdev));
					}
					disks.at(mountpoint).fstype = fstype;

					if (not v_contains(last_found, mountpoint))
						redraw = true;
				}
				endmntent(mnttab);
			} else {
				Logger::error("Failed to read the mount table {}", MNT_MNTTAB);
			}

			//? Remove disks no longer mounted or filtered out
			if (swap_disk and has_swap) found.push_back("swap");
			for (auto it = disks.begin(); it != disks.end();) {
				if (not v_contains(found, it->first)) {
					disk_lv.erase(it->first);
					it = disks.erase(it);
				}
				else
					it++;
			}
			if (found.size() != last_found.size()) redraw = true;
			last_found = std::move(found);

			//? Get disk/partition stats
			for (auto &[mountpoint, disk] : disks) {
				if (mountpoint == "swap") continue;
				struct statvfs vfs;
				if (statvfs(mountpoint.c_str(), &vfs) < 0) {
					Logger::warning("Failed to get disk/partition stats with statvfs() for: {}", mountpoint);
					continue;
				}
				disk.total = static_cast<int64_t>(vfs.f_blocks) * vfs.f_frsize;
				disk.free = static_cast<int64_t>(vfs.f_bfree) * vfs.f_frsize;
				disk.used = disk.total - disk.free;
				if (disk.total != 0) {
					disk.used_percent = round((double)disk.used * 100 / disk.total);
					disk.free_percent = 100 - disk.used_percent;
				} else {
					disk.used_percent = 0;
					disk.free_percent = 0;
				}
			}

			//? Setup disks order in UI and add swap if enabled
			mem.disks_order.clear();
			if (disks.contains("/"))
				mem.disks_order.push_back("/");
			if (swap_disk and has_swap) {
				mem.disks_order.push_back("swap");
				if (not disks.contains("swap"))
					disks["swap"] = {"", "swap"};
				disks.at("swap").total = mem.stats.at("swap_total");
				disks.at("swap").used = mem.stats.at("swap_used");
				disks.at("swap").free = mem.stats.at("swap_free");
				disks.at("swap").used_percent = mem.percent.at("swap_used").back();
				disks.at("swap").free_percent = mem.percent.at("swap_free").back();
			}
			for (const auto &name : last_found)
				if (not is_in(name, "/", "swap"))
					mem.disks_order.push_back(name);

			disk_ios = 0;
			collect_disk(disks);

			old_uptime = uptime;
		}
		return mem;
	}

}  // namespace Mem

namespace Net {
	std::unordered_map<string, net_info> current_net;
	net_info empty_net = {};
	vector<string> interfaces;
	string selected_iface;
	int errors = 0;
	std::unordered_map<string, uint64_t> graph_max = {{"download", {}}, {"upload", {}}};
	std::unordered_map<string, array<int, 2>> max_count = {{"download", {}}, {"upload", {}}};
	bool rescale = true;
	uint64_t timestamp = 0;

	//? The MIB-II octet counters are 32 bits wide. Keep the last reading and a 64 bit running total per interface.
	struct wide_counter {
		uint32_t last{};
		uint64_t total{};
		bool seen{};

		uint64_t update(const uint32_t now) {
			if (seen) total += static_cast<uint32_t>(now - last);
			else total = now;
			last = now;
			seen = true;
			return total;
		}
	};
	std::unordered_map<string, array<wide_counter, 2>> counters;

	//* Read received and sent bytes, and the link state, of every interface from libnm
	static bool get_ifstats(std::unordered_map<string, std::tuple<uint64_t, uint64_t>> &ifstats, std::unordered_map<string, bool> &link_up) {
		const int fd = open_mib("/dev/ip", O_RDONLY, 0, NM_ASYNC_OFF);
		if (fd < 0) return false;
		int count = 0;
		unsigned int len = sizeof(count);
		struct nmparms parms;
		parms.objid = ID_ifNumber;
		parms.buffer = &count;
		parms.len = &len;
		const int status = get_mib_info(fd, &parms);
		close_mib(fd);
		if (status < 0 or count < 1) return false;

		vector<nmapi_phystat> phystat(count);
		len = count * sizeof(nmapi_phystat);
		if (get_physical_stat(phystat.data(), &len) < 0) return false;

		for (const auto &entry : phystat) {
			const string iface = entry.nm_device;
			if (iface.empty()) continue;
			auto &counter = counters[iface];
			ifstats[iface] = std::tuple(counter[0].update(entry.if_entry.ifInOctets), counter[1].update(entry.if_entry.ifOutOctets));
			link_up[iface] = (entry.if_entry.ifOper == 1);
		}
		return true;
	}

	auto collect(bool no_update) -> net_info & {
		auto &net = current_net;
		auto &config_iface = Config::getS("net_iface");
		auto net_sync = Config::getB("net_sync");
		auto net_auto = Config::getB("net_auto");
		auto new_timestamp = time_ms();

		if (not no_update and errors < 3) {
			//? Get interface list using getifaddrs() wrapper
			IfAddrsPtr if_addrs {};
			if (if_addrs.get_status() != 0) {
				errors++;
				Logger::error("Net::collect() -> getifaddrs() failed with id {}", if_addrs.get_status());
				redraw = true;
				return empty_net;
			}

			std::unordered_map<string, std::tuple<uint64_t, uint64_t>> ifstats;
			std::unordered_map<string, bool> link_up;
			if (static bool warned = false; not get_ifstats(ifstats, link_up) and not warned) {
				warned = true;
				Logger::error("failed getting network interface counters");
			}

			int family = 0;
			static_assert(INET6_ADDRSTRLEN >= INET_ADDRSTRLEN); // 46 >= 16, compile-time assurance.
			enum { IPBUFFER_MAXSIZE = INET6_ADDRSTRLEN }; // manually using the known biggest value, guarded by the above static_assert
			char ip[IPBUFFER_MAXSIZE];
			interfaces.clear();

			//? Iteration over all items in getifaddrs() list
			for (auto *ifa = if_addrs.get(); ifa != nullptr; ifa = ifa->ifa_next) {
				if (ifa->ifa_addr == nullptr) continue;
				family = ifa->ifa_addr->sa_family;
				const string iface = ifa->ifa_name;
				//? Update available interfaces vector and get status of interface
				if (not v_contains(interfaces, iface)) {
					interfaces.push_back(iface);
					net[iface].connected = (ifa->ifa_flags & IFF_UP) and (not link_up.contains(iface) or link_up.at(iface));

					// An interface can have more than one IP of the same family associated with it,
					// but we pick only the first one to show in the NET box.
					// Note: Interfaces without any IPv4 and IPv6 set are still valid and monitorable!
					net[iface].ipv4.clear();
					net[iface].ipv6.clear();
				}
				//? Get IPv4 address
				if (family == AF_INET) {
					if (net[iface].ipv4.empty()) {
						if (nullptr != inet_ntop(family, &(reinterpret_cast<struct sockaddr_in*>(ifa->ifa_addr)->sin_addr), ip, IPBUFFER_MAXSIZE)) {
							net[iface].ipv4 = ip;
						} else {
							int errsv = errno;
							Logger::error("Net::collect() -> Failed to convert IPv4 to string for iface {}, errno: {}", iface, strerror(errsv));
						}
					}
				}
			}

			//? Get total received and transmitted bytes
			for (const auto &iface : interfaces) {
				for (const string dir : {"download", "upload"}) {
					auto &saved_stat = net.at(iface).stat.at(dir);
					auto &bandwidth = net.at(iface).bandwidth.at(dir);
					uint64_t val = dir == "download" ? std::get<0>(ifstats[iface]) : std::get<1>(ifstats[iface]);

					//? Update speed, total and top values
					if (val < saved_stat.last) {
						saved_stat.rollover += saved_stat.last;
						saved_stat.last = 0;
					}
					if (cmp_greater((unsigned long long)saved_stat.rollover + (unsigned long long)val, numeric_limits<uint64_t>::max())) {
						saved_stat.rollover = 0;
						saved_stat.last = 0;
					}
					saved_stat.speed = round((double)(val - saved_stat.last) / ((double)(new_timestamp - timestamp) / 1000));
					if (saved_stat.speed > saved_stat.top) saved_stat.top = saved_stat.speed;
					if (saved_stat.offset > val + saved_stat.rollover) saved_stat.offset = 0;
					saved_stat.total = (val + saved_stat.rollover) - saved_stat.offset;
					saved_stat.last = val;

					//? Add values to graph
					bandwidth.push_back(saved_stat.speed);
					while (cmp_greater(bandwidth.size(), width * 2)) bandwidth.pop_front();

					//? Set counters for auto scaling
					if (net_auto and selected_iface == iface) {
						if (saved_stat.speed > graph_max[dir]) {
							++max_count[dir][0];
							if (max_count[dir][1] > 0) --max_count[dir][1];
						} else if (graph_max[dir] > 10 << 10 and saved_stat.speed < graph_max[dir] / 10) {
							++max_count[dir][1];
							if (max_count[dir][0] > 0) --max_count[dir][0];
						}
					}
				}
			}

			//? Clean up net map if needed
			if (net.size() > interfaces.size()) {
				for (auto it = net.begin(); it != net.end();) {
					if (not v_contains(interfaces, it->first))
						it = net.erase(it);
					else
						it++;
				}
			}

			timestamp = new_timestamp;
		}
		//? Return empty net_info struct if no interfaces was found
		if (net.empty())
			return empty_net;

		//? Find an interface to display if selected isn't set or valid
		if (selected_iface.empty() or not v_contains(interfaces, selected_iface)) {
			max_count["download"][0] = max_count["download"][1] = max_count["upload"][0] = max_count["upload"][1] = 0;
			redraw = true;
			if (net_auto) rescale = true;
			if (not config_iface.empty() and v_contains(interfaces, config_iface))
				selected_iface = config_iface;
			else {
				//? Sort interfaces by total upload + download bytes
				auto sorted_interfaces = interfaces;
				rng::sort(sorted_interfaces, [&](const auto &a, const auto &b) {
					return cmp_greater(net.at(a).stat["download"].total + net.at(a).stat["upload"].total,
									   net.at(b).stat["download"].total + net.at(b).stat["upload"].total);
				});
				selected_iface.clear();
				//? Try to set to a connected interface
				for (const auto &iface : sorted_interfaces) {
					if (net.at(iface).connected) selected_iface = iface;
					break;
				}
				//? If no interface is connected set to first available
				if (selected_iface.empty() and not sorted_interfaces.empty())
					selected_iface = sorted_interfaces.at(0);
				else if (sorted_interfaces.empty())
					return empty_net;
			}
		}

		//? Calculate max scale for graphs if needed
		if (net_auto) {
			bool sync = false;
			for (const auto &dir : {"download", "upload"}) {
				for (const auto &sel : {0, 1}) {
					if (rescale or max_count[dir][sel] >= 5) {
						const long long avg_speed = (net[selected_iface].bandwidth[dir].size() > 5
														? std::accumulate(net.at(selected_iface).bandwidth.at(dir).rbegin(), net.at(selected_iface).bandwidth.at(dir).rbegin() + 5, 0ll) / 5
														: net[selected_iface].stat[dir].speed);
						graph_max[dir] = max(uint64_t(avg_speed * (sel == 0 ? 1.3 : 3.0)), (uint64_t)10 << 10);
						max_count[dir][0] = max_count[dir][1] = 0;
						redraw = true;
						if (net_sync) sync = true;
						break;
					}
				}
				//? Sync download/upload graphs if enabled
				if (sync) {
					const auto other = (string(dir) == "upload" ? "download" : "upload");
					graph_max[other] = graph_max[dir];
					max_count[other][0] = max_count[other][1] = 0;
					break;
				}
			}
		}

		rescale = false;
		return net.at(selected_iface);
	}
}  // namespace Net

namespace Proc {

	vector<proc_info> current_procs;
	std::unordered_map<long, string> uid_user;
	string current_sort;
	string current_filter;
	bool current_rev = false;
	bool is_tree_mode;

	uint64_t cputimes;
	int collapse = -1, expand = -1, toggle_children = -1, collapse_all = -1;
	uint64_t old_cputimes = 0;
	atomic<int> numpids = 0;
	int filter_found = 0;

	detail_container detailed;
	static std::unordered_set<size_t> dead_procs;

	string get_status(char s) {
		if (const auto state = proc_states.find(s); state != proc_states.end()) return state->second;
		if (s == 'I') return "Idle";
		return "Unknown";
	}

	//? Translate a pstat process state to the letters the rest of btop knows
	static char state_char(const long state) {
		switch (state) {
			case PS_RUN: return 'R';
			case PS_SLEEP: return 'S';
			case PS_STOP: return 'T';
			case PS_ZOMBIE: return 'Z';
			case PS_IDLE: return 'I';
			default: return 'W';
		}
	}

	//? Full command line of a process. pst_cmd in pst_status stops at 63 characters.
	static string command_line(const size_t pid) {
		char buf[1024];
		union pstun pu;
		pu.pst_command = buf;
		if (pstat(PSTAT_GETCOMMANDLINE, pu, sizeof(buf) - 1, 1, pid) == -1) return "";
		buf[sizeof(buf) - 1] = '\0';
		return buf;
	}

	//* Get detailed info for selected process
	void _collect_details(const size_t pid, vector<proc_info> &procs) {
		if (pid != detailed.last_pid) {
			detailed = {};
			detailed.last_pid = pid;
			detailed.skip_smaps = not Config::getB("proc_info_smaps");
		}

		//? Copy proc_info for process from proc vector
		auto p_info = rng::find(procs, pid, &proc_info::pid);
		if (p_info == procs.end()) return;
		detailed.entry = *p_info;

		//? Update cpu percent deque for process cpu graph
		if (not Config::getB("proc_per_core")) detailed.entry.cpu_p *= Shared::coreCount;
		detailed.cpu_percent.push_back(clamp((long long)round(detailed.entry.cpu_p), 0ll, 100ll));
		while (cmp_greater(detailed.cpu_percent.size(), width)) detailed.cpu_percent.pop_front();

		//? Process runtime : current time - start time (both in unix time - seconds since epoch)
		struct timeval currentTime;
		gettimeofday(&currentTime, nullptr);
		// only interested in second granularity, so ignoring tc_usec
		if (detailed.entry.state != 'X') detailed.elapsed = sec_to_dhms(currentTime.tv_sec - detailed.entry.cpu_s);
		else detailed.elapsed = sec_to_dhms(detailed.entry.death_time);
		if (detailed.elapsed.size() > 8) detailed.elapsed.resize(detailed.elapsed.size() - 3);

		//? Get parent process name
		if (detailed.parent.empty()) {
			auto p_entry = rng::find(procs, detailed.entry.ppid, &proc_info::pid);
			if (p_entry != procs.end()) detailed.parent = p_entry->name;
		}

		//? Expand process status from single char to explanative string
		detailed.status = get_status(detailed.entry.state);

		detailed.mem_bytes.push_back(detailed.entry.mem);
		detailed.memory = floating_humanizer(detailed.entry.mem);

		if (detailed.first_mem == -1 or detailed.first_mem < detailed.mem_bytes.back() / 2 or detailed.first_mem > detailed.mem_bytes.back() * 4) {
			detailed.first_mem = min((uint64_t)detailed.mem_bytes.back() * 2, Mem::get_totalMem());
			redraw = true;
		}

		while (cmp_greater(detailed.mem_bytes.size(), width)) detailed.mem_bytes.pop_front();
	}

	//* Collects and sorts process information from pstat
	auto collect(bool no_update) -> vector<proc_info> & {
		const auto &sorting = Config::getS("proc_sorting");
		auto reverse = Config::getB("proc_reversed");
		const auto &filter = Config::getS("proc_filter");
		auto per_core = Config::getB("proc_per_core");
		auto tree = Config::getB("proc_tree");
		auto show_detailed = Config::getB("show_detailed");
		const auto pause_proc_list = Config::getB("pause_proc_list");
		const size_t detailed_pid = Config::getI("detailed_pid");
		bool should_filter = current_filter != filter;
		if (should_filter) current_filter = filter;
		bool sorted_change = (sorting != current_sort or reverse != current_rev or should_filter);
		bool tree_mode_change = tree != is_tree_mode;
		if (sorted_change) {
			current_sort = sorting;
			current_rev = reverse;
		}
		if (tree_mode_change) is_tree_mode = tree;

		const int cmult = (per_core) ? Shared::coreCount : 1;
		bool got_detailed = false;

		static vector<size_t> found;

		//* Use pids from last update if only changing filter, sorting or tree options
		if (no_update and not current_procs.empty()) {
			if (show_detailed and detailed_pid != detailed.last_pid) _collect_details(detailed_pid, current_procs);
		} else {
			//* ---------------------------------------------Collection start----------------------------------------------

			should_filter = true;
			found.clear();
			struct timeval currentTime;
			gettimeofday(&currentTime, nullptr);
			const double timeNow = currentTime.tv_sec + (currentTime.tv_usec / 1'000'000);

			//? Clock ticks spent in every cpu state on every cpu since boot
			cputimes = 0;
			if (struct pst_dynamic psd; pstat_getdynamic(&psd, sizeof(psd), 1, 0) != -1) {
				for (int i = 0; i < Cpu::ST_COUNT; i++) cputimes += psd.psd_cpu_time[i];
			}
			const uint64_t cpu_interval = max((uint64_t)1, cputimes - old_cputimes);

			static vector<struct pst_status> pst(64);
			int idx = 0;
			int count;
			while ((count = pstat_getproc(pst.data(), sizeof(struct pst_status), pst.size(), idx)) > 0) {
				idx = pst[count - 1].pst_idx + 1;
				for (int i = 0; i < count; i++) {
					const struct pst_status &kproc = pst[i];
					const size_t pid = (size_t)kproc.pst_pid;
					if (pid < 1) continue;
					found.push_back(pid);

					//? Check if pid already exists in current_procs
					bool no_cache = false;
					auto find_old = rng::find(current_procs, pid, &proc_info::pid);
					//? Only add new processes if not paused
					if (find_old == current_procs.end()) {
						if (not pause_proc_list) {
							current_procs.push_back({pid});
							find_old = current_procs.end() - 1;
							no_cache = true;
						}
						else continue;
					}
					else if (dead_procs.contains(pid)) continue;

					auto &new_proc = *find_old;

					//? Get program name, command, username, parent pid, nice and status
					if (no_cache) {
						new_proc.name = kproc.pst_ucomm;
						new_proc.cmd = command_line(pid);
						if (new_proc.cmd.empty()) new_proc.cmd = kproc.pst_cmd;
						if (new_proc.cmd.empty()) new_proc.cmd = new_proc.name;
						if (new_proc.cmd.size() > 1000) {
							new_proc.cmd.resize(1000);
							new_proc.cmd.shrink_to_fit();
						}
						new_proc.ppid = kproc.pst_ppid;
						new_proc.cpu_s = kproc.pst_start;
						const long uid = kproc.pst_uid;
						if (not uid_user.contains(uid)) {
							struct passwd *pwd = getpwuid(uid);
							uid_user[uid] = (pwd != nullptr ? string(pwd->pw_name) : to_string(uid));
						}
						new_proc.user = uid_user.at(uid);
					}
					new_proc.p_nice = kproc.pst_nice;
					new_proc.state = state_char(kproc.pst_stat);

					//? Clock ticks this process has run since it started
					const uint64_t cpu_t = kproc.pst_cptickstotal;

					new_proc.mem = static_cast<uint64_t>(kproc.pst_rssize) * Shared::pageSize;
					new_proc.threads = max((long long)1, (long long)kproc.pst_nlwps);

					//? Process cpu usage since last update
					if (no_cache) {
						//? No earlier reading to compare with, so start from the kernel's own estimate
						new_proc.cpu_p = clamp(100.0 * kproc.pst_pctcpu * cmult / Shared::coreCount, 0.0, 100.0 * Shared::coreCount);
					} else {
						const uint64_t ticks = (cpu_t > new_proc.cpu_t ? cpu_t - new_proc.cpu_t : 0);
						new_proc.cpu_p = clamp(round(cmult * 1000.0 * ticks / cpu_interval) / 10.0, 0.0, 100.0 * Shared::coreCount);
					}

					//? Process cumulative cpu usage since process start
					new_proc.cpu_c = ((double)cpu_t * 100 / Shared::clkTck) / max(1.0, timeNow - new_proc.cpu_s);

					//? Update cached value with latest cpu times
					new_proc.cpu_t = cpu_t;

					if (show_detailed and not got_detailed and new_proc.pid == detailed_pid) {
						got_detailed = true;
					}
				}
			}

			//? Clear dead processes from current_procs if not paused
			if (not pause_proc_list) {
				auto eraser = rng::remove_if(current_procs, [&](const auto& element) { return not v_contains(found, element.pid); });
				current_procs.erase(eraser.begin(), eraser.end());
				if (!dead_procs.empty()) dead_procs.clear();
			}
			//? Set correct state of dead processes if paused
			else {
				const bool keep_dead_proc_usage = Config::getB("keep_dead_proc_usage");
				for (auto& r : current_procs) {
					if (rng::find(found, r.pid) == found.end()) {
						if (r.state != 'X') {
							struct timeval currentTime;
							gettimeofday(&currentTime, nullptr);
							r.death_time = currentTime.tv_sec - r.cpu_s;
						}
						r.state = 'X';
						dead_procs.emplace(r.pid);
						//? Reset cpu usage for dead processes if paused and option is set
						if (!keep_dead_proc_usage) {
							r.cpu_p = 0.0;
							r.mem = 0;
						}
					}
				}
			}

			//? Update the details info box for process if active
			if (show_detailed and got_detailed) {
				_collect_details(detailed_pid, current_procs);
			} else if (show_detailed and not got_detailed and detailed.status != "Dead") {
				detailed.status = "Dead";
				redraw = true;
			}

			old_cputimes = cputimes;

		}

		//* ---------------------------------------------Collection done-----------------------------------------------

		//* Match filter if defined
		if (should_filter) {
			filter_found = 0;
			for (auto& p : current_procs) {
				if (not tree and not filter.empty()) {
						if (not s_contains_ic(to_string(p.pid), filter)
						and not s_contains_ic(p.name, filter)
						and not s_contains_ic(p.cmd, filter)
						and not s_contains_ic(p.user, filter)) {
							p.filtered = true;
							filter_found++;
							}
						else {
							p.filtered = false;
						}
					}
				else {
					p.filtered = false;
				}
			}
		}

		//* Sort processes
		if ((sorted_change or tree_mode_change) or (not no_update and not pause_proc_list)) {
			proc_sorter(current_procs, sorting, reverse, tree);
		}

		//* Generate tree view if enabled
		if (tree and not current_procs.empty() and (not no_update or should_filter or sorted_change)) {
			bool locate_selection = false;
			if (auto find_pid = (collapse != -1 ? collapse : expand); find_pid != -1) {
				auto collapser = rng::find(current_procs, find_pid, &proc_info::pid);
				if (collapser != current_procs.end()) {
					if (collapse == expand) {
						collapser->collapsed = not collapser->collapsed;
					}
					else if (collapse > -1) {
						collapser->collapsed = true;
					}
					else if (expand > -1) {
						collapser->collapsed = false;
					}
					if (Config::ints.at("proc_selected") > 0) locate_selection = true;
				}
				collapse = expand = -1;
			}

			if (collapse_all != -1) {
				toggle_tree_collapse(current_procs);
				collapse_all = -1;
				if (Config::ints.at("proc_selected") > 0) locate_selection = true;
			}

			if (should_filter or not filter.empty()) filter_found = 0;

			vector<tree_proc> tree_procs;
			tree_procs.reserve(current_procs.size());

			if (!pause_proc_list) {
				for (auto& p : current_procs) {
					if (not v_contains(found, p.ppid)) p.ppid = 0;
				}
			}

			//? Stable sort to retain selected sorting among processes with the same parent
			rng::stable_sort(current_procs, rng::less{}, & proc_info::ppid);

			//? Auto-collapse processes with many children when entering tree mode
			_auto_collapse_oversized(current_procs, tree_mode_change);

			//? Start recursive iteration over processes with the lowest shared parent pids
			for (auto& p : rng::equal_range(current_procs, current_procs.at(0).ppid, rng::less{}, &proc_info::ppid)) {
				_tree_gen(p, current_procs, tree_procs, 0, false, filter, false, no_update, should_filter);
			}

			//? Recursive sort over tree structure to account for collapsed processes in the tree
			int index = 0;
			tree_sort(tree_procs, sorting, reverse, (pause_proc_list and not (sorted_change or tree_mode_change)), index, current_procs.size());

			//? Recursive construction of ASCII tree prefixes.
			for (auto t = tree_procs.begin(); t != tree_procs.end(); ++t) {
				_collect_prefixes(*t, t == tree_procs.end() - 1);
			}

			//? Final sort based on tree index
			rng::stable_sort(current_procs, rng::less {}, &proc_info::tree_index);

			//? Move current selection/view to the selected process when collapsing/expanding in the tree
			if (locate_selection) {
				int loc = rng::find(current_procs, Proc::selected_pid, &proc_info::pid)->tree_index;
				if (Config::ints.at("proc_start") >= loc or Config::ints.at("proc_start") <= loc - Proc::select_max)
					Config::ints.at("proc_start") = max(0, loc - 1);
				Config::ints.at("proc_selected") = loc - Config::ints.at("proc_start") + 1;
			}
		}

		numpids = (int)current_procs.size() - filter_found;
		return current_procs;
	}
}  // namespace Proc

namespace Tools {
	double system_uptime() {
		struct timeval currTime;
		gettimeofday(&currTime, nullptr);
		if (Shared::bootTime > 0 and currTime.tv_sec > Shared::bootTime) return currTime.tv_sec - Shared::bootTime;
		return 0.0;
	}
}  // namespace Tools
