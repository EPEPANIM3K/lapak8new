import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:lapak8new/core/constants/app_colors.dart';
import 'package:lapak8new/core/constants/app_dimens.dart';
import 'package:lapak8new/core/constants/app_text_styles.dart';
import 'package:lapak8new/features/admin/admin_route_observer.dart';
import 'package:lapak8new/features/admin/screens/user_form_screen.dart';
import 'package:lapak8new/features/admin/services/user_repository.dart';
import 'package:lapak8new/shared/widgets/confirm_dialog.dart';

enum _UserFilter { all, student, teacher, suspended }

class ManageUsersScreen extends StatefulWidget {
  const ManageUsersScreen({super.key});

  @override
  State<ManageUsersScreen> createState() => _ManageUsersScreenState();
}

class _ManageUsersScreenState extends State<ManageUsersScreen>
    with AdminRouteRefresh<ManageUsersScreen> {
  _UserFilter _filter = _UserFilter.all;
  String _query = '';
  int _requestId = 0;
  List<AppUser> _users = const [];
  UserStats _stats = const UserStats(students: 0, staff: 0, suspended: 0);
  int _total = 0;
  bool _loading = true;
  bool _hasLoaded = false;
  String? _error;
  Timer? _searchTimer;
  Future<void>? _loadFuture;
  bool _reloadAfterCurrent = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    super.dispose();
  }

  @override
  String get adminRouteLocation => '/admin/manage';

  @override
  Future<void> refreshAdminData() => _load();

  Future<void> _load({bool queueIfBusy = false}) {
    final inFlight = _loadFuture;
    if (inFlight != null) {
      if (queueIfBusy) _reloadAfterCurrent = true;
      return inFlight;
    }
    final future = _performLoad();
    _loadFuture = future;
    return future.whenComplete(() {
      if (identical(_loadFuture, future)) _loadFuture = null;
      if (_reloadAfterCurrent && mounted) {
        _reloadAfterCurrent = false;
        _load();
      }
    });
  }

  Future<void> _performLoad() async {
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final results = await Future.wait([
        userRepository.fetchUsers(
          query: _query,
          peran: _filter == _UserFilter.student ? 'siswa' : null,
          peranList: _filter == _UserFilter.teacher ? ['guru', 'staf'] : null,
          suspended: _filter == _UserFilter.suspended ? true : null,
        ),
        userRepository.fetchStats(),
      ]);
      if (!mounted || requestId != _requestId) return;
      final users = results[0] as List<AppUser>;
      setState(() {
        _users = users;
        _total = users.length;
        _stats = results[1] as UserStats;
        _loading = false;
        _hasLoaded = true;
      });
    } catch (_) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = 'Gagal memuat data pengguna. Periksa koneksi, lalu coba lagi.';
        _loading = false;
      });
    }
  }

  void _search(String value) {
    _searchTimer?.cancel();
    _query = value;
    _searchTimer = Timer(
      const Duration(milliseconds: 350),
      () => _load(queueIfBusy: true),
    );
  }

  void _selectFilter(_UserFilter filter) {
    setState(() => _filter = filter);
    _load(queueIfBusy: true);
  }

  Future<void> _createAccount() async {
    final data = await UserFormScreen.show(context, isAdmin: true);
    if (data == null || !mounted) return;
    try {
      // Konversi role dari UserFormScreen (pakai nilai lama: student/teacher/staff)
      // ke nilai skema baru: siswa/guru/staf
      final peranBaru = switch (data.role) {
        'student' => 'siswa',
        'teacher' => 'guru',
        'staff' => 'staf',
        _ => data.role,
      };
      await userRepository.createAccount(
        nama: data.name,
        email: data.email,
        password: data.password,
        peran: peranBaru,
        kelas: data.roleClass,
        nomorInduk: data.idNumber,
        nomorTelepon: data.phone,
        aktif: data.active,
        photoBytes: data.photo,
        photoFileName: data.photoFileName,
      );
      if (!mounted) return;
      _showMessage('Akun berhasil dibuat.');
      await _load(queueIfBusy: true);
    } catch (_) {
      if (mounted) {
        _showMessage(
          'Gagal membuat akun. Periksa data dan koneksi, lalu coba lagi.',
          isError: true,
        );
      }
    }
  }

  Future<void> _editAccount(AppUser user) async {
    // Konversi balik peran skema baru → nilai UserFormData (lama) agar form berjalan
    final roleForm = switch (user.peran) {
      'siswa' => 'student',
      'guru' => 'teacher',
      'staf' => 'staff',
      _ => user.peran,
    };
    final data = await UserFormScreen.show(
      context,
      isAdmin: true,
      initial: UserFormData(
        name: user.nama,
        password: '',
        email: user.email,
        idNumber: user.nomorInduk ?? '',
        roleClass: user.kelas,
        role: roleForm,
        active: user.aktif,
        phone: user.nomorTelepon ?? '',
        photoUrl: user.fotoUrl,
        userSubcategory: switch (user.peran) {
          'guru' => 'guru',
          'siswa' => 'siswa',
          _ => null,
        },
      ),
    );
    if (data == null || !mounted) return;

    final peranBaru = switch (data.role) {
      'student' => 'siswa',
      'teacher' => 'guru',
      'staff' => 'staf',
      _ => data.role,
    };

    try {
      await userRepository.updateUser(
        user.id,
        nama: data.name,
        phone: data.phone,
        kelas: data.roleClass,
        nomorInduk: data.idNumber,
        peran: peranBaru,
        aktif: data.active,
        photoBytes: data.photo,
        photoFileName: data.photoFileName,
        removePhoto: data.removePhoto,
      );
      if (data.email != user.email) {
        await userRepository.updateEmail(user.id, data.email);
      }
      if (data.password.isNotEmpty) {
        await userRepository.resetPassword(user.id, data.password);
      }
      if (!mounted) return;
      _showMessage('Perubahan akun berhasil disimpan.');
      await _load(queueIfBusy: true);
    } catch (_) {
      if (!mounted) return;
      _showMessage(
        'Perubahan akun gagal disimpan sepenuhnya. Periksa data, lalu coba lagi.',
        isError: true,
      );
      await _load(queueIfBusy: true);
    }
  }

  Future<void> _reactivate(AppUser user) async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => ConfirmDialog(
        icon: Symbols.lock_open,
        title: 'Buka Suspend Akun?',
        message: 'Akun ${user.nama} akan dapat digunakan kembali.',
        confirmText: 'Buka Akses',
        confirmIcon: Symbols.key,
        onConfirm: () => _setActive(user, true),
      ),
    );
  }

  Future<void> _confirmSuspend(AppUser user) async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => ConfirmDialog(
        icon: Symbols.lock,
        title: 'Tangguhkan Akun?',
        message:
            'Akun ${user.nama} tidak dapat digunakan sampai diaktifkan '
            'kembali oleh admin.',
        confirmText: 'Tangguhkan',
        confirmIcon: Symbols.lock,
        confirmColor: AppColors.error,
        iconColor: AppColors.error,
        iconBackground: AppColors.errorContainer,
        onConfirm: () => _setActive(user, false),
      ),
    );
  }

  Future<void> _confirmDelete(AppUser user) async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (_) => ConfirmDialog(
        icon: Symbols.delete,
        title: 'Hapus Akun?',
        message:
            'Akun ${user.nama} akan dihapus permanen. Riwayat peminjaman yang selesai tetap disimpan tanpa kaitan identitas. Akun dengan proses peminjaman atau pengembalian aktif tidak dapat dihapus.',
        confirmText: 'Hapus Akun',
        confirmIcon: Symbols.delete,
        confirmColor: AppColors.error,
        iconColor: AppColors.error,
        iconBackground: AppColors.errorContainer,
        onConfirm: () => _deleteUser(user),
      ),
    );
  }

  Future<void> _deleteUser(AppUser user) async {
    try {
      await userRepository.deleteUser(user.id);
      if (!mounted) return;
      _showMessage('Akun berhasil dihapus.');
      await _load(queueIfBusy: true);
    } on UserRepositoryException catch (error) {
      if (!mounted) return;
      if (error.code == 'USER_HAS_ACTIVE_BORROWINGS') {
        await showDialog<void>(
          context: context,
          barrierColor: Colors.black54,
          builder: (_) => ConfirmDialog(
            icon: Symbols.warning_amber,
            title: 'Akun sedang digunakan',
            message: error.message,
            confirmText: 'Mengerti',
            confirmIcon: Symbols.check,
            confirmColor: AppColors.error,
            iconColor: AppColors.error,
            iconBackground: AppColors.errorContainer,
            showCancel: false,
            onConfirm: () {},
          ),
        );
        return;
      }
      _showMessage(error.message, isError: true);
    } catch (_) {
      if (!mounted) return;
      _showMessage(
        'Gagal menghapus akun. Periksa apakah akun masih memiliki data terkait.',
        isError: true,
      );
    }
  }

  Future<void> _setActive(AppUser user, bool aktif) async {
    try {
      await userRepository.setActive(user.id, aktif);
      if (!mounted) return;
      _showMessage(aktif ? 'Akun diaktifkan kembali.' : 'Akun ditangguhkan.');
      await _load(queueIfBusy: true);
    } catch (_) {
      if (mounted) {
        _showMessage(
          'Gagal memperbarui status akun. Coba lagi.',
          isError: true,
        );
      }
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? AppColors.error : null,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.mobileGutter,
            AppSpacing.md,
            AppSpacing.mobileGutter,
            AppSpacing.md,
          ),
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Kelola Pengguna',
                        style: AppTextStyles.headlineMd(
                          color: AppColors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Kelola akun siswa, guru, dan staf',
                        style: AppTextStyles.bodyMd(color: AppColors.slate600),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_loading && _hasLoaded)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: ElevatedButton.icon(
                onPressed: _createAccount,
                icon: const Icon(Symbols.add_circle, size: 22),
                label: Text(
                  'Tambah Akun Baru',
                  style: AppTextStyles.labelLg(
                    weight: FontWeight.w700,
                    color: AppColors.onPrimary,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.onPrimary,
                  elevation: 0,
                  shape: const StadiumBorder(),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _StatCard(
                    label: 'Siswa Terdaftar',
                    value: '${_stats.students}',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _StatCard(
                    label: 'Guru & Staf',
                    value: '${_stats.staff}',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _StatCard(
                    label: 'Akun Ditangguhkan',
                    value: '${_stats.suspended}',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _StatCard(
                    label: 'Total Pengguna',
                    value: '${_stats.students + _stats.staff}',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            _SearchField(onChanged: _search),
            const SizedBox(height: 16),
            _buildFilterChips(),
            const SizedBox(height: 16),
            if (_loading && !_hasLoaded)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Column(
                  children: [
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: AppTextStyles.bodyMd(color: AppColors.error),
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: _load,
                      icon: const Icon(Symbols.refresh),
                      label: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            if (_hasLoaded && _error == null && _users.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Center(
                  child: Text(
                    'Tidak ada data pengguna',
                    style: AppTextStyles.bodyMd(color: AppColors.slate500),
                  ),
                ),
              ),
            if (_users.isNotEmpty)
              for (final user in _users) ...[
                _UserCard(
                  user: user,
                  onManage: () => _editAccount(user),
                  onReactivate: () => _reactivate(user),
                  onSuspend: () => _confirmSuspend(user),
                  onDelete: () => _confirmDelete(user),
                ),
                const SizedBox(height: 16),
              ],
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChips() {
    final filters = <(String, _UserFilter)>[
      ('Semua ($_total)', _UserFilter.all),
      ('Siswa (${_stats.students})', _UserFilter.student),
      ('Guru & Staf (${_stats.staff})', _UserFilter.teacher),
      ('Ditangguhkan (${_stats.suspended})', _UserFilter.suspended),
    ];
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: filters.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final (label, value) = filters[index];
          final selected = _filter == value;
          return GestureDetector(
            onTap: () => _selectFilter(value),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: selected
                    ? AppColors.primary
                    : AppColors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(AppRadius.full),
                boxShadow: selected ? null : AppShadows.sm,
              ),
              child: Text(
                label,
                style: AppTextStyles.labelMd(
                  weight: FontWeight.w700,
                  color: selected ? AppColors.onPrimary : AppColors.onSurface,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Widgets lokal
// ---------------------------------------------------------------------------

class _StatCard extends StatelessWidget {
  const _StatCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(28),
        boxShadow: AppShadows.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTextStyles.bodySm(
              weight: FontWeight.w500,
              color: AppColors.slate600,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: AppTextStyles.headlineMd(
              color: AppColors.onSurface,
            ).copyWith(fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.onChanged});

  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(AppRadius.full),
        boxShadow: AppShadows.sm,
      ),
      child: TextField(
        onChanged: onChanged,
        style: AppTextStyles.bodyMd(color: AppColors.onSurface),
        decoration: InputDecoration(
          hintText: 'Cari nama, email, NISN / NIP, atau kelas...',
          hintStyle: AppTextStyles.bodyMd(color: AppColors.slate500),
          prefixIcon: const Icon(Symbols.search, color: AppColors.slate600),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
    );
  }
}

class _UserCard extends StatelessWidget {
  const _UserCard({
    required this.user,
    required this.onManage,
    required this.onReactivate,
    required this.onSuspend,
    required this.onDelete,
  });

  final AppUser user;
  final VoidCallback onManage;
  final VoidCallback onReactivate;
  final VoidCallback onSuspend;
  final VoidCallback onDelete;

  String get _initials {
    final words = user.nama.trim().split(RegExp(r'\s+'));
    return words.take(2).map((word) => word[0]).join().toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final idLabel = user.isSiswa ? 'NISN' : 'NIP';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(28),
        boxShadow: AppShadows.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: AppColors.primaryFixed,
                child: user.fotoUrl != null && user.fotoUrl!.isNotEmpty
                    ? ClipOval(
                        child: Image.network(
                          user.fotoUrl!,
                          width: 48,
                          height: 48,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Text(
                            _initials,
                            style: AppTextStyles.labelLg(
                              weight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      )
                    : Text(
                        _initials,
                        style: AppTextStyles.labelLg(
                          weight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.nama,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.headlineSm(
                        color: AppColors.onSurface,
                      ).copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      user.email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.bodySm(color: AppColors.slate600),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _Pill(label: user.roleLabel),
              if (user.kelas != null && user.kelas!.isNotEmpty)
                _Pill(label: user.kelas!),
              _Pill(label: '$idLabel: ${user.nomorInduk ?? '-'}'),
              _Pill(label: user.aktif ? 'Aktif' : 'Ditangguhkan'),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _ActionButton(
                  label: 'Kelola Akun',
                  icon: Symbols.manage_accounts,
                  onPressed: onManage,
                ),
              ),
              const SizedBox(width: 8),
              if (!user.aktif)
                Expanded(
                  child: _ActionButton(
                    label: 'Buka Suspend',
                    icon: Symbols.lock_open,
                    onPressed: onReactivate,
                  ),
                )
              else
                IconButton(
                  tooltip: 'Tangguhkan akun',
                  onPressed: onSuspend,
                  icon: const Icon(Symbols.lock, color: AppColors.error),
                ),
              IconButton(
                tooltip: 'Hapus akun',
                onPressed: onDelete,
                icon: const Icon(Symbols.delete, color: AppColors.error),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.primaryFixed,
        borderRadius: BorderRadius.circular(AppRadius.full),
      ),
      child: Text(
        label,
        style: AppTextStyles.labelSm(
          weight: FontWeight.w700,
          color: AppColors.primary,
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 40,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        label: Text(
          label,
          style: AppTextStyles.labelMd(
            weight: FontWeight.w700,
            color: AppColors.primary,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primaryFixed,
          foregroundColor: AppColors.primary,
          elevation: 0,
          shape: const StadiumBorder(),
        ),
      ),
    );
  }
}
