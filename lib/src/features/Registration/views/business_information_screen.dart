import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_routes.dart';
import '../../../core/services/address_lookup_service.dart';
import 'package:awe_pay/src/features/Registration/models/registration_draft.dart';
import 'package:awe_pay/src/features/Registration/utils/registration_validator.dart';
import '../../system_admin/views/widgets/admin_primary_button.dart';
import '../../system_admin/views/widgets/admin_scaffold.dart';
import '../../system_admin/views/widgets/admin_text_field.dart';

class BusinessInformationScreen extends StatefulWidget {
  const BusinessInformationScreen({super.key});

  @override
  State<BusinessInformationScreen> createState() =>
      _BusinessInformationScreenState();
}

class _BusinessInformationScreenState extends State<BusinessInformationScreen> {
  final TextEditingController _businessNameController = TextEditingController();
  final TextEditingController _registrationNumberController =
      TextEditingController();
  final TextEditingController _sarsReferenceNumberController =
      TextEditingController();
  final TextEditingController _streetAddressController =
      TextEditingController();
  final TextEditingController _cityController = TextEditingController();
  final TextEditingController _postalCodeController = TextEditingController();
  String? _selectedProvince;
  String? _errorMessage;
  String? _businessNameError;
  String? _registrationNumberError;
  String? _sarsReferenceNumberError;
  String? _streetAddressError;
  String? _cityError;
  String? _postalCodeError;
  String? _provinceError;
  String? _countryError;

  final AddressLookupService _addressService = AddressLookupService();
  final FocusNode _addressFocusNode = FocusNode();
  Timer? _addressDebounce;
  List<AddressSuggestion> _addressSuggestions = [];

  static const List<String> _provinces = [
    'Eastern Cape',
    'Free State',
    'Gauteng',
    'KwaZulu-Natal',
    'Limpopo',
    'Mpumalanga',
    'Northern Cape',
    'North West',
    'Western Cape',
  ];

  @override
  void initState() {
    super.initState();
    _addressFocusNode.addListener(() {
      if (!_addressFocusNode.hasFocus) {
        setState(() => _addressSuggestions = []);
      }
    });
  }

  @override
  void dispose() {
    _addressDebounce?.cancel();
    _addressFocusNode.dispose();
    _businessNameController.dispose();
    _registrationNumberController.dispose();
    _sarsReferenceNumberController.dispose();
    _streetAddressController.dispose();
    _cityController.dispose();
    _postalCodeController.dispose();
    super.dispose();
  }

  void _validateBusinessDetails() {
    setState(() {
      final businessName = _businessNameController.text.trim();
      final registrationNumber = _registrationNumberController.text.trim();
      final sarsReferenceNumber =
          _sarsReferenceNumberController.text.trim();
      _businessNameError = RegistrationValidator.businessName(businessName);
      _registrationNumberError = registrationNumber.isEmpty
          ? null
          : RegistrationValidator.registrationNumber(registrationNumber);
      _sarsReferenceNumberError = sarsReferenceNumber.isEmpty
          ? null
          : RegistrationValidator.sarsReferenceNumber(sarsReferenceNumber);
      _streetAddressError =
          RegistrationValidator.streetAddress(_streetAddressController.text.trim());
      _cityError = RegistrationValidator.city(_cityController.text.trim());
      _postalCodeError =
          RegistrationValidator.postalCode(_postalCodeController.text.trim());
    });
  }

  void _onAddressChanged(String value) {
    setState(() {
      _streetAddressError = RegistrationValidator.streetAddress(value.trim());
    });
    _addressDebounce?.cancel();
    _addressDebounce = Timer(const Duration(milliseconds: 800), () async {
      final results = await _addressService.search(value);
      if (!mounted || _streetAddressController.text != value) return;
      setState(() => _addressSuggestions = results);
    });
  }

  void _applyAddressSuggestion(AddressSuggestion suggestion) {
    setState(() {
      if (suggestion.street.isNotEmpty) {
        _streetAddressController.text = suggestion.street;
      }
      if (suggestion.city.isNotEmpty) {
        _cityController.text = suggestion.city;
      }
      if (suggestion.postalCode.isNotEmpty) {
        _postalCodeController.text = suggestion.postalCode;
      }
      final province = _matchProvince(suggestion.province);
      if (province != null) {
        _selectedProvince = province;
        _provinceError = null;
      }
      _addressSuggestions = [];
      _streetAddressError = null;
      _cityError = null;
      _postalCodeError = null;
    });
  }

  String? _matchProvince(String? raw) {
    if (raw == null) return null;
    String normalize(String s) =>
        s.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
    final target = normalize(raw);
    for (final province in _provinces) {
      if (normalize(province) == target) return province;
    }
    return null;
  }

  Widget _buildAddressField() {
    return RawAutocomplete<AddressSuggestion>(
      textEditingController: _streetAddressController,
      focusNode: _addressFocusNode,
      optionsBuilder: (textEditingValue) {
        // Suggestions are already filtered server-side for the typed query;
        // re-filtering by the full text here would drop every result whose
        // label doesn't literally contain everything the user typed.
        return _addressSuggestions;
      },
      onSelected: _applyAddressSuggestion,
      fieldViewBuilder: (
        context,
        textEditingController,
        focusNode,
        onFieldSubmitted,
      ) {
        return TextFormField(
          controller: textEditingController,
          focusNode: focusNode,
          onChanged: _onAddressChanged,
          style: const TextStyle(color: Colors.black),
          decoration: InputDecoration(
            labelText: 'Street Address',
            hintText: 'Enter street address',
            hintStyle: TextStyle(color: Colors.grey.shade400),
            errorText: _streetAddressError,
            suffixIcon: IconTheme(
              data: IconThemeData(color: Colors.grey.shade400),
              child: const Icon(Icons.home_outlined, size: 18),
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: Colors.grey.shade300),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: Colors.grey.shade300),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFE8A28D)),
            ),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          ),
        );
      },
      optionsViewBuilder: (context, onSelected, options) {
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            color: Colors.white,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240, maxWidth: 420),
              child: ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: options.length,
                itemBuilder: (context, index) {
                  final option = options.elementAt(index);
                  return ListTile(
                    dense: true,
                    leading: const Icon(Icons.place_outlined, size: 18),
                    title: Text(
                      option.label,
                      style: const TextStyle(fontSize: 13),
                    ),
                    onTap: () => onSelected(option),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  void _handleNext() {
    final businessName = _businessNameController.text.trim();
    final registrationNumber = _registrationNumberController.text.trim();
    final sarsReferenceNumber = _sarsReferenceNumberController.text.trim();
    final streetAddress = _streetAddressController.text.trim();
    final city = _cityController.text.trim();
    final postalCode = _postalCodeController.text.trim();
    final province = _selectedProvince ?? '';
    final country = 'South Africa';

    setState(() {
      _businessNameError = RegistrationValidator.businessName(businessName);
      _registrationNumberError = registrationNumber.isEmpty
          ? null
          : RegistrationValidator.registrationNumber(registrationNumber);
      _sarsReferenceNumberError = sarsReferenceNumber.isEmpty
          ? null
          : RegistrationValidator.sarsReferenceNumber(sarsReferenceNumber);
      _streetAddressError =
          RegistrationValidator.streetAddress(streetAddress);
      _cityError = RegistrationValidator.city(city);
      _postalCodeError = RegistrationValidator.postalCode(postalCode);
      _provinceError = province.isEmpty ? 'Please select a province' : null;
      _countryError = null;
      _errorMessage = null;
    });

    if (_businessNameError != null ||
        _streetAddressError != null ||
        _cityError != null ||
        _postalCodeError != null ||
        _provinceError != null ||
        _countryError != null) {
      return;
    }

    registrationDraft.businessName = businessName;
    registrationDraft.registrationNumber = registrationNumber;
    registrationDraft.sarsReferenceNumber = sarsReferenceNumber;
    registrationDraft.streetAddress = streetAddress;
    registrationDraft.city = city;
    registrationDraft.postalCode = postalCode;
    registrationDraft.province = province;
    registrationDraft.country = country;
    context.push(AppRoutes.subscriptionSelection);
  }

  @override
  Widget build(BuildContext context) {
    return AdminScaffold(
      title: 'Business Information',
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminTextField(
                label: 'Business Name',
                hintText: 'Enter your businesses name',
                controller: _businessNameController,
                suffixIcon: Icon(Icons.business_outlined, size: 18),
                errorText: _businessNameError,
                onChanged: (_) => _validateBusinessDetails(),
              ),
              const SizedBox(height: 18),
              AdminTextField(
                label: 'Registration Number',
                hintText: 'Enter your business registration number',
                controller: _registrationNumberController,
                suffixIcon: Icon(Icons.tag_outlined, size: 18),
                errorText: _registrationNumberError,
                onChanged: (_) => _validateBusinessDetails(),
              ),
              const SizedBox(height: 18),
              AdminTextField(
                label: 'SARS Reference Number',
                hintText: 'Enter your SARS reference number',
                controller: _sarsReferenceNumberController,
                keyboardType: TextInputType.number,
                suffixIcon: Icon(Icons.grid_view_outlined, size: 18),
                errorText: _sarsReferenceNumberError,
                onChanged: (_) => _validateBusinessDetails(),
              ),
              const SizedBox(height: 24),
              const Text(
                'Physical Address',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1A1A1A),
                ),
              ),
              const SizedBox(height: 16),
              _buildAddressField(),
              const SizedBox(height: 18),
              AdminTextField(
                label: 'City',
                hintText: 'Enter city',
                controller: _cityController,
                suffixIcon: Icon(Icons.location_city_outlined, size: 18),
                errorText: _cityError,
                onChanged: (_) => _validateBusinessDetails(),
              ),
              const SizedBox(height: 18),
              AdminTextField(
                label: 'Postal Code',
                hintText: 'Enter postal code',
                controller: _postalCodeController,
                keyboardType: TextInputType.number,
                suffixIcon:
                    const Icon(Icons.markunread_mailbox_outlined, size: 18),
                errorText: _postalCodeError,
                onChanged: (_) => _validateBusinessDetails(),
              ),
              const SizedBox(height: 18),
              const Text(
                'Province',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                initialValue: _selectedProvince,
                isExpanded: true,
                decoration: InputDecoration(
                  hintText: 'Select province',
                  suffixIcon: const Icon(Icons.map_outlined, size: 18),
                  border: const OutlineInputBorder(),
                  errorText: _provinceError,
                ),
                items: _provinces
                    .map(
                      (province) =>
                          DropdownMenuItem(value: province, child: Text(province)),
                    )
                    .toList(),
                onChanged: (value) {
                  setState(() {
                    _selectedProvince = value;
                    _provinceError = null;
                  });
                },
              ),
              const SizedBox(height: 28),
              if (_errorMessage != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    _errorMessage!,
                    style: const TextStyle(color: Colors.red),
                  ),
                ),
              AdminPrimaryButton(
                label: 'Next',
                icon: Icons.arrow_forward,
                onPressed: _handleNext,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
